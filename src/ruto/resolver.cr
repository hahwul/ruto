require "./execution_plan"

module Ruto
  class Resolver
    # Resume the current candidate after visiting one of its prerequisites.
    private class Frame
      getter name : String
      getter candidate = 0
      property dependency = 0

      def initialize(@name)
      end

      def reject : Nil
        @candidate += 1
        @dependency = 0
      end
    end

    @candidates : Hash(String, Array(Task))
    @forced = {} of String => Array(Task)
    @selected = {} of String => Task
    @unavailable = Set(String).new
    @tools = {} of String => String?
    @hints = {} of String => String

    def initialize(tasks : Array(Task), @path : String? = ENV["PATH"]?)
      @candidates = tasks.group_by(&.name)
    end

    def resolve(name : String, using_tool : String? = nil, arguments = [] of String) : ExecutionPlan
      resolve([name], using_tool, arguments)
    end

    def resolve(names : Array(String), using_tool : String? = nil, arguments = [] of String) : ExecutionPlan
      raise Error.new("expected at least one task") if names.empty?
      reset
      # Pin all explicit targets before visiting any dependency.
      roots = names.uniq
      roots.each do |name|
        options = candidates(name)
        if using_tool
          matching = options.select { |task| task.condition == using_tool }
          if matching.empty?
            tools = options.compact_map(&.condition).uniq
            hint = Ruto.suggestion(using_tool, tools)
            raise Error.new("no [#{using_tool}] candidate for '#{name}'.#{hint} Run 'ruto --show #{name}' to see all candidates")
          end
          @forced[name] = matching
        end
      end

      reported = Set(String).new
      roots.each do |name|
        next if choose(name)
        reasons = rejections(name, reported).join("\n  ")
        raise Error.new("no runnable candidate for '#{name}':\n  #{reasons}\nCheck PATH or add an alternative in Rutofile")
      end

      ExecutionPlan.new(roots, @selected) do |task|
        path = task.condition.try { |tool| @tools[tool] }
        args = task.name == names.last && !arguments.empty? ? arguments : nil
        Selection.new(task, path, rejections(task.name, reported), args, @forced.has_key?(task.name))
      end
    end

    # Evaluate candidates independently, including those after the first match.
    def each_candidate(name : String, & : Task, Array(String), Bool ->) : Nil
      reset
      candidates(name).each do |task|
        @selected.delete(name)
        @unavailable.delete(name)
        @forced[name] = [task]
        begin
          blocked = choose(name) ? [] of String : rejections(name, Set(String).new)
        rescue ex : Error
          yield task, [ex.message.to_s], true
          next
        end
        yield task, blocked, false
      end
    ensure
      @forced.clear
    end

    # Share decisions across the inventory. Full plans for every root would
    # repeatedly traverse the same dependency chains.
    def each_status(& : String, Task?, String? ->) : Nil
      reset
      invalid = {} of String => String
      @candidates.each_key do |name|
        if origin = invalid[name]?
          yield name, nil, "see '#{origin}'"
          next
        end
        begin
          task = choose(name, invalid)
        rescue ex : Error
          yield name, nil, ex.message
          next
        end
        yield name, task, nil
      end
    end

    def executable(tool : String) : String?
      @tools.fetch(tool) { @tools[tool] = Process.find_executable(tool, @path) }
    end

    private def reset : Nil
      @selected.clear
      @unavailable.clear
      @forced.clear
      @tools.clear
      @hints.clear
    end

    private def candidates(name : String) : Array(Task)
      @forced[name]? || @candidates[name]? || begin
        hint = Ruto.suggestion(name, @candidates.each_key)
        raise Error.new("undefined task '#{name}'.#{hint} Run 'ruto' to list available tasks")
      end
    end

    private def choose(root : String, invalid : Hash(String, String)? = nil) : Task?
      if chosen = @selected[root]?
        return chosen
      end
      return if @unavailable.includes?(root)
      stack = [Frame.new(root)]
      active = Set{root}
      while frame = stack.last?
        task = candidates(frame.name)[frame.candidate]?
        if task
          if frame.dependency.zero? && !available?(task)
            frame.reject
            next
          end

          if dependency = task.dependencies[frame.dependency]?
            frame.dependency += 1
            if invalid && (origin = invalid[dependency]?)
              raise Error.new("#{task.location}: invalid dependency '#{dependency}' (see '#{origin}')")
            end
            visit_dependency(task, dependency, stack, active)
            next
          end

          if task.dependencies.any? { |dep| @unavailable.includes?(dep) }
            frame.reject
            next
          end
          @selected[frame.name] = task
        else
          @unavailable << frame.name
        end
        active.delete(frame.name)
        stack.pop
      end
      @selected[root]?
    rescue ex : Error
      # Doctor should report a broken chain once, even for very deep cycles.
      if invalid && stack
        stack.each { |entry| invalid[entry.name] = root }
      end
      raise ex
    end

    private def visit_dependency(task : Task, name : String, stack : Array(Frame), active : Set(String)) : Nil
      return if @selected.has_key?(name) || @unavailable.includes?(name)
      unless @candidates.has_key?(name)
        hint = Ruto.dependency_hint(name, @candidates, @hints)
        raise Error.new("#{task.location}: undefined task '#{name}' required by '#{task.name}'. " \
                        "Define '#{name}:' or correct the dependency.#{hint}")
      end
      unless active.add?(name)
        path = stack.map(&.name).push(name).join(" -> ")
        raise Error.new("#{task.location}: circular dependency: #{path}. Remove a dependency from this cycle")
      end
      stack << Frame.new(name)
    end

    private def available?(task : Task) : Bool
      return true unless tool = task.condition
      !executable(tool).nil?
    end

    # Explain a blocked subtree once, without copying every descendant's
    # diagnostic into each of its ancestors during resolution.
    private def rejections(name : String, reported : Set(String)) : Array(String)
      reasons = [] of String
      return reasons if candidates(name).first == @selected[name]?

      pending = [{name, 0}]
      while frame = pending.pop?
        key, index = frame
        next if index.zero? && !reported.add?(key)
        task = candidates(key)[index]?
        next unless task && task != @selected[key]?

        # Report this candidate's blockers before moving on to its alternatives.
        pending << {key, index + 1}
        if available?(task)
          missing = task.dependencies.select { |dep| @unavailable.includes?(dep) }.uniq
          reasons << "#{task.description}: requires #{missing.join(", ")}"
          missing.reverse_each { |dep| pending << {dep, 0} }
        else
          reasons << "#{task.description}: '#{task.condition}' missing or not executable on PATH"
        end
      end
      reasons
    end
  end
end
