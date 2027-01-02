require "./execution_plan"

module Ruto
  class Resolver
    HOST_OS = {% if flag?(:darwin) %} "macos" {% elsif flag?(:linux) %} "linux" {% elsif flag?(:win32) %} "windows" {% else %} "unknown" {% end %}

    # Resume the current candidate after visiting one of its prerequisites.
    private class Frame
      getter name : String
      getter options : Array(Task)
      getter candidate = 0
      property dependency = 0

      def initialize(@name, @options)
      end

      def reject : Nil
        @candidate += 1
        @dependency = 0
      end
    end

    @candidates : Hash(String, Array(Task))
    @aliases = {} of String => String
    @forced = {} of String => Array(Task)
    @selected = {} of String => Task
    @unavailable = Set(String).new
    @tools = {} of String => String?
    getter missing_tools = Set(String).new
    @missing_file = false
    @files = {} of String => Bool
    @hints = {} of String => String

    def initialize(tasks : Array(Task), @path : String? = ENV["PATH"]?,
                   @simulate : Set(String)? = nil, @without : Set(String)? = nil, @os : String = HOST_OS,
                   @file : String? = nil)
      @candidates = Task.by_name(tasks, @aliases)
    end

    def canonical(name : String) : String
      @aliases[name]? || name
    end

    def invocation(*, inspection = false) : String
      command = Ruto.invocation(@file)
      if inspection
        if tools = @simulate
          command += " " + Process.quote(["--tools", tools.join(',')])
        elsif excluded = @without
          command += " " + Process.quote(["--without", excluded.join(',')])
        end
      end
      command
    end

    def file_hint : String?
      "Ruto checks files relative to '#{Dir.current}' before any task runs." if @missing_file
    end

    private def availability_hint(roots : Array(String), blocked : Set(String)) : String
      hints = [] of String
      if hint = file_hint
        hints << hint
      end
      unless @missing_tools.empty?
        hints << (simulated? ? "Check the simulated tools and project conditions." : "Check PATH and executable permissions.")
      end
      if @forced.any? { |name, pinned| blocked.includes?(name) && pinned.size < @candidates[name].size }
        hints << "To preview automatic selection without --using, run\n  #{invocation(inspection: true)} --dry-run #{Process.quote(roots)}"
      end
      hints.empty? ? "Add an alternative for #{@os} in #{@file || "Rutofile"}." : hints.join('\n')
    end

    def resolve(name : String, using_tool : String? = nil, arguments = [] of String, *, explain = true, validate_arguments = true) : ExecutionPlan
      resolve([name], using_tool, arguments, explain: explain, validate_arguments: validate_arguments)
    end

    def resolve(names : Array(String), using_tool : String? = nil, arguments = [] of String, *, explain = true, validate_arguments = true) : ExecutionPlan
      with_selections(names, using_tool) do |roots, selected|
        last = canonical(names.last)
        if validate_arguments && selected.each_value.any?(&.dependency_arguments)
          vectors = resolve_arguments(roots, selected, last, arguments) do |task, dependency, _, _|
            raise Error.new("#{task.location}: conflicting arguments for shared task '#{dependency}'. " \
                            "Pass the same arguments on all paths")
          end
        end
        reported = Set(String).new
        # Winners enter the hash after their dependencies. If no task
        # failed, every visited edge belonged to a winning route. A failed
        # condition alone never visits that candidate's dependencies.
        ExecutionPlan.new(roots, selected, ordered: @unavailable.empty?) do |task|
          args = vectors ? vectors[task.name] : (arguments if task.name == last)
          args = nil if args.try(&.empty?)
          forced = @forced.has_key?(task.name) ? using_tool : nil
          task.argument_spec.try &.validate(task, args, invocation, forced) if validate_arguments
          # Normal execution never prints rejected routes. Avoid probing tools
          # skipped by short-circuit conditions just to build an unused message.
          rejected = explain ? rejections(task.name, reported) : [] of String
          Selection.new(task, tool_paths(task), rejected, args, forced)
        end
      end
    end

    # Track the word being completed as prefixes and suffixes are added.
    # Neither CLI arguments nor dependency literals can contain NUL.
    private CURSOR = "\0"

    def argument_choices(names, last, using_tool, previous : Array(String)) : Array(String)
      with_selections(names, using_tool) do |roots, selected|
        last = canonical(last)
        # A second path can pin the unfinished word to exactly one value.
        required = nil
        vectors = resolve_arguments(roots, selected, last, previous + [CURSOR]) do |_, _, left, right|
          return [] of String unless left.size == right.size
          left.zip(right) do |a, b|
            next if a == b
            return [] of String unless a == CURSOR || b == CURSOR
            value = a == CURSOR ? b : a
            return [] of String if required && required != value
            required = value
          end
        end
        specs = [] of Tuple(ArgumentSpec, Int32)
        choices = selected[last].argument_spec.try(&.choices[previous.size + 1]?)
        vectors.each do |name, values|
          next unless spec = selected[name].argument_spec
          return [] of String if (limit = spec.maximum) && values.size > limit
          if value = required
            values.each_with_index(1) do |arg, position|
              return [] of String unless spec.accepts?(position, arg == CURSOR ? value : arg)
            end
            next
          end
          next unless offset = values.index(CURSOR)
          index = offset + 1
          next unless spec.constraints.has_key?(index)
          choices ||= spec.choices[index]?
          specs << {spec, index}
        end
        if value = required
          return [value]
        end
        return [] of String unless choices
        choices.to_a.select! { |value| specs.all? { |spec, index| spec.accepts?(index, value) } }
      end
    rescue Regex::Error
      [] of String
    end

    # Compare the actual argument lists along winning edges. A fixed list
    # and a forwarded one may refer to the same invocation.
    private def resolve_arguments(roots, selected, last, arguments, &) : Hash(String, Array(String))
      empty = [] of String
      vectors = roots.to_h { |name| {name, name == last ? arguments : empty} }
      pending = roots.dup
      while name = pending.pop?
        task = selected[name]
        task.dependencies.each_with_index do |dependency, index|
          parts = task.dependency_arguments.try(&.[index]?)
          # A bare reference never overrides the final explicit target.
          next if dependency == last && !parts
          expected = parts ? expand_arguments(parts, vectors[name]) : empty
          if existing = vectors[dependency]?
            yield task, dependency, existing, expected if existing != expected
          else
            vectors[dependency] = expected
            pending << dependency
          end
        end
      end
      vectors
    end

    private def expand_arguments(parts, arguments) : Array(String)
      return parts unless parts.includes?("$@")
      return arguments if parts.size == 1
      values = Array(String).new(parts.size - 1 + arguments.size)
      parts.each do |part|
        part == "$@" ? values.concat(arguments) : values << part
      end
      values
    end

    # Finish planning before exposing any results. The cache can contain
    # runnable prerequisites of rejected routes, so follow only winning edges
    # from the roots. It is valid only until the next resolution.
    def with_selections(names : Array(String), using_tool : String? = nil, &)
      raise Error.new("expected at least one task") if names.empty?
      reset
      # Pin all explicit targets before visiting any dependency.
      roots = @aliases.empty? ? names.uniq : names.map { |name| canonical(name) }.uniq!
      roots.each_with_index do |name, index|
        options = candidates(name, after_target: index > 0)
        if using_tool
          matching = options.select { |task| task.tools.includes?(using_tool) }
          if matching.empty?
            tools = options.flat_map(&.tools).uniq
            hint = Ruto.suggestion(using_tool, tools)
            raise UsageError.new("no [#{using_tool}] candidate for '#{name}'", "To see all candidates, run",
              hint, "#{invocation(inspection: true)} --show #{name}")
          end
          @forced[name] = matching
        end
      end

      roots.each do |name|
        next if choose(name)
        reported = Set(String).new
        reasons = rejections(name, reported).join("\n  ")
        reported << name
        raise Error.new("no runnable candidate for '#{name}':\n  #{reasons}\n#{availability_hint(roots, reported)}")
      end

      yield roots, @selected
    end

    record Route, task : Task, blockers : Array(String), selected : Bool, invalid : Bool = false do
      def status : String
        return "invalid" if invalid
        blockers.empty? ? "available" : "unavailable"
      end
    end

    # Evaluate every candidate, but a winner or an invalid definition ends
    # automatic selection. Later candidates remain useful for diagnostics.
    def each_candidate(name : String, & : Route ->) : Nil
      name = canonical(name)
      reset
      reported = Set(String).new
      invalid = {} of String => String
      decided = false
      candidates(name).each do |task|
        @selected.delete(name)
        @unavailable.delete(name)
        @forced[name] = [task]
        begin
          blocked = choose(name, invalid, origin: task.location) ? [] of String : rejections(name, reported, under_header: true)
        rescue ex : Error
          # Only the root changes between candidates. Reuse broken prerequisites
          # but allow a later route to diagnose its own back edge to the root.
          invalid.delete(name)
          decided = true
          yield Route.new(task, [ex.message.to_s], false, invalid: true)
          next
        end
        selected = !decided && blocked.empty?
        decided ||= selected
        yield Route.new(task, blocked, selected)
      end
    ensure
      @forced.delete(name)
      @selected.delete(name)
      @unavailable.delete(name)
    end

    def inspected_tools
      @tools.each_key
    end

    def candidate_number(task : Task) : Int32
      @candidates[task.name].index!(task) + 1
    end

    # Use the same declaration numbers as --show, even with --using. Comparing
    # headers here must not probe tools or resolve dependencies after the winner.
    def candidate_number_if_ambiguous(winner : Task) : Int32?
      options = @candidates[winner.name]
      return if options.size == 1

      conditions = winner.conditions.to_set
      shared = options.any? do |other|
        other != winner && other.conditions.size == conditions.size &&
          other.conditions.all? { |condition| conditions.includes?(condition) }
      end
      candidate_number(winner) if shared
    end

    # Count only candidates matching the active --using filter, without
    # evaluating any of the declarations after the winner.
    def untried_count(winner : Task) : Int32
      options = candidates(winner.name)
      options.size - options.index!(winner) - 1
    end

    # The full tree includes disabled alternatives as well as chosen paths.
    # Validate the graph first, then use the execution resolver for decisions.
    def all_routes(root : String) : Hash(String, Array(Route))
      root = canonical(root)
      reset
      candidates(root)
      order = Ruto.dependency_order(@candidates, [root]) do |task, path|
        raise Error.new("#{task.location}: potential circular dependency: #{path}. Remove a dependency from this cycle")
      end
      choose(root)
      needed = Set{root}
      routes = {} of String => Array(Route)
      # Parents precede their prerequisites in reverse postorder. Only follow
      # winners here: a cached, runnable task may belong to a rejected route.
      order.reverse_each do |name|
        winner = @selected[name]? if needed.includes?(name)
        needed.concat(winner.dependencies) if winner
        routes[name] = @candidates[name].map do |task|
          blockers = missing_conditions(task)
          task.dependencies.each do |dependency|
            require_defined(task, dependency)
            blockers << "blocked dependency '#{dependency}'" unless choose(dependency)
          end
          Route.new(task, blockers, winner == task)
        end
      end
      routes
    end

    def simulated? : Bool
      !@simulate.nil? || !@without.nil?
    end

    # Share decisions across the inventory. Full plans for every root would
    # repeatedly traverse the same dependency chains.
    def each_status(& : String, Task?, String?, String? ->) : Nil
      each_status.each { |status| yield *status }
    end

    # Start one inventory now, but evaluate tasks lazily so a caller can
    # inspect tools first and reuse those PATH lookups for every task.
    def each_status
      reset
      invalid = {} of String => String
      @candidates.each_key.map do |name|
        if origin = invalid[name]?
          next {name, nil, "see '#{origin}'", nil}
        end
        begin
          task = choose(name, invalid)
        rescue ex : Error
          next {name, nil, ex.message, nil}
        end
        {name, task, nil, task ? nil : blocker_summary(name)}
      end
    end

    # Doctor already resolved this task. Show one local cause per route and
    # leave the full chain to --show, even when a prerequisite is shared.
    private def blocker_summary(name : String) : String
      routes = @candidates[name]
      return first_blocker(routes.first) if routes.size == 1
      summary = routes.first(2).map { |task| first_blocker(task) }.uniq.join(" / ")
      routes.size > 2 ? "#{summary} (+#{routes.size - 2} more)" : summary
    end

    private def first_blocker(task : Task) : String
      each_missing_condition(task) do |kind, value|
        case kind
        when :os   then return "requires #{value}"
        when :file then return "missing file '#{value}'"
        when :tool
          return "'#{value}' excluded by --without" if excluded?(value)
          return "missing tool '#{value}'"
        end
      end
      dependency = task.dependencies.find! { |dep| @unavailable.includes?(dep) }
      "blocked by '#{dependency}'"
    end

    def excluded?(tool : String) : Bool
      !!@without.try(&.includes?(tool))
    end

    def executable(tool : String) : String?
      @tools.fetch(tool) do
        @tools[tool] = if simulated = @simulate
                         "#{tool} (simulated)" if simulated.includes?(tool)
                       elsif !excluded?(tool)
                         Process.find_executable(tool, @path)
                       end
      end
    end

    private def reset : Nil
      @selected.clear
      @unavailable.clear
      @forced.clear
      @tools.clear
      @missing_tools.clear
      @missing_file = false
      @files.clear
      @hints.clear
    end

    private def candidates(name : String, *, after_target = false) : Array(Task)
      @forced[name]? || @candidates[name]? || begin
        hint = Ruto.suggestion(name, @candidates.each_key.chain(@aliases.each_key))
        advice = "To list available tasks, run"
        if after_target
          advice = "Pass arguments to the last task after '--' (ruto TASK -- ARGS). #{advice}"
        end
        raise UsageError.new("undefined task '#{name}'", advice, hint, invocation)
      end
    end

    private def choose(root : String, invalid : Hash(String, String)? = nil, *, origin : String = root) : Task?
      if chosen = @selected[root]?
        return chosen
      end
      return if @unavailable.includes?(root)
      options = candidates(root)
      return choose_leaf(options.first) if options.size == 1 && options.first.dependencies.empty?
      stack = [Frame.new(root, options)]
      active = Set{root}
      while frame = stack.last?
        task = frame.options[frame.candidate]?
        if task
          if frame.dependency.zero? && !available?(task)
            frame.reject
            next
          end

          if dependency = task.dependencies[frame.dependency]?
            frame.dependency += 1
            if invalid && (previous = invalid[dependency]?)
              origin = previous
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
      # Point back to the first diagnosis instead of tracing a shared chain again.
      if invalid && stack
        stack.each { |entry| invalid[entry.name] = origin }
      end
      raise ex
    end

    # A single declaration with no outgoing edges can never form a cycle.
    # Wide trees and doctor inventories need no traversal state for it.
    private def choose_leaf(task : Task) : Task?
      if available?(task)
        @selected[task.name] = task
      else
        @unavailable << task.name
        nil
      end
    end

    private def require_defined(task : Task, name : String) : Array(Task)
      @forced[name]? || @candidates[name]? || begin
        hint = Ruto.dependency_hint(name, @candidates, @aliases, @hints)
        raise Error.new("#{task.location}: undefined task '#{name}' required by '#{task.name}'. " \
                        "Define '#{name}:' or correct the dependency.#{hint}")
      end
    end

    private def visit_dependency(task : Task, name : String, stack : Array(Frame), active : Set(String)) : Nil
      return if @selected.has_key?(name) || @unavailable.includes?(name)
      options = require_defined(task, name)
      if options.size == 1 && options.first.dependencies.empty?
        choose_leaf(options.first)
        return
      end
      unless active.add?(name)
        path = stack.map(&.name).push(name).join(" -> ")
        raise Error.new("#{task.location}: circular dependency: #{path}. Remove a dependency from this cycle")
      end
      stack << Frame.new(name, options)
    end

    private def file_available?(path : String) : Bool
      @files.fetch(path) { @files[path] = File.file?(path) }
    end

    private def tool_paths(task : Task) : String?
      if task.conditions.size == 1
        task.each_tool { |tool| return @tools[tool] }
        return
      end
      return if task.conditions.empty? || task.tools.empty?
      return @tools[task.tools.first] if task.tools.size == 1
      task.tools.join(", ") { |tool| @tools[tool].not_nil! }
    end

    private def available?(task : Task) : Bool
      each_missing_condition(task) { return false }
      true
    end

    # Planning and the inventory can stop on the first failure. Detailed
    # inspection uses the same tests but collects every missing condition.
    private def each_missing_condition(task : Task, & : Symbol, String ->) : Nil
      return if task.conditions.empty?
      if os = task.os
        yield :os, os if os != @os
      end
      task.each_tool { |tool| yield :tool, tool unless executable(tool) }
      task.each_file { |file| yield :file, file unless file_available?(file) }
    end

    def missing_conditions(task : Task) : Array(String)
      missing = [] of String
      each_missing_condition(task) do |kind, value|
        case kind
        when :os
          missing << "requires #{value} (current OS: #{@os})"
        when :file
          @missing_file = true if !task.os || task.os == @os
          missing << "missing file '#{value}'"
        when :tool
          @missing_tools << value if !task.os || task.os == @os
          detail = if @simulate
                     "missing from simulated tools"
                   elsif excluded?(value)
                     "excluded by --without"
                   else
                     "missing or not executable on PATH"
                   end
          missing << "'#{value}' #{detail}"
        end
      end
      missing
    end

    private def rejections(name : String, reported : Set(String), *, under_header = false) : Array(String)
      reasons = [] of String
      each_rejection(name, reported) do |task, causes, depth|
        if under_header
          causes.each { |cause| reasons << (depth.zero? ? cause : "#{task.description}: #{cause}") }
        else
          reasons << "#{task.description}: #{causes.join(", ")}"
        end
      end
      reasons
    end

    # Explain the last resolution without visiting alternatives after the
    # winner. Keep shared failures compact and preserve the dependency depth.
    def each_rejection(name : String, reported : Set(String), & : Task, Array(String), Int32 ->) : Nil
      return if candidates(name).first == @selected[name]?
      pending = [{name, 0, 0}]
      while frame = pending.pop?
        key, index, depth = frame
        # Always explain the candidate being inspected, even when an earlier
        # alternative already reported the same blocked prerequisite.
        next if index.zero? && key != name && !reported.add?(key)
        task = candidates(key)[index]?
        next unless task && task != @selected[key]?

        # Report this candidate's blockers before moving on to its alternatives.
        pending << {key, index + 1, depth}
        if available?(task)
          missing = task.dependencies.select { |dep| @unavailable.includes?(dep) }.uniq
          yield task, ["requires #{missing.join(", ")}"], depth
          missing.reverse_each { |dep| pending << {dep, 0, depth + 1} }
        else
          yield task, missing_conditions(task), depth
        end
      end
    end
  end
end
