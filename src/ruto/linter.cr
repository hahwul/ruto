require "./task"

module Ruto
  # Lint every declaration, including routes this machine will never choose.
  class Linter
    @candidates : Hash(String, Array(Task))

    def initialize(tasks : Array(Task))
      @candidates = tasks.group_by(&.name)
    end

    def issues : Array(String)
      problems = [] of String
      hints = {} of String => String
      @candidates.each_value do |variants|
        earlier = {} of String? => Array(Task)
        variants.each do |task|
          seen = Set(String).new
          task.dependencies.each do |dep|
            if !seen.add?(dep)
              problems << "#{task.location}: duplicate dependency '#{dep}' in '#{task.label}'"
            elsif !@candidates.has_key?(dep)
              hint = Ruto.dependency_hint(dep, @candidates, hints)
              problems << "#{task.location}: undefined task '#{dep}' required by '#{task.name}'.#{hint}"
            end
          end
          next if variants.size == 1

          # An earlier candidate wins whenever its requirements are a subset.
          shadow = shadowing(earlier[nil]?, seen)
          if task.condition && !shadow
            shadow = shadowing(earlier[task.condition]?, seen)
          end
          if shadow
            problems << "#{task.location}: unreachable candidate '#{task.label}'. " \
                        "#{shadow.description} always matches first in automatic selection"
          else
            (earlier[task.condition] ||= [] of Task) << task
          end
        end
      end
      check_cycles(problems)
      problems
    end

    private def shadowing(earlier : Array(Task)?, dependencies : Set(String)) : Task?
      earlier.try &.find { |task| task.dependencies.all? { |dep| dependencies.includes?(dep) } }
    end

    # Use the union of candidate edges to find potential cycles independently
    # of PATH. Keep the path on the heap, as in the execution resolver.
    private def check_cycles(problems : Array(String)) : Nil
      done = Set(String).new
      active = Set(String).new
      @candidates.each_key do |root|
        next if done.includes?(root)
        active << root
        stack = [{root, 0, 0}]
        while frame = stack.pop?
          name, candidate, index = frame
          if task = @candidates[name][candidate]?
            if dep = task.dependencies[index]?
              stack << {name, candidate, index + 1}
              next if done.includes?(dep) || !@candidates.has_key?(dep)
              if active.add?(dep)
                stack << {dep, 0, 0}
              else
                path = stack.map(&.first).push(dep).join(" -> ")
                problems << "#{task.location}: potential circular dependency: #{path}"
              end
            else
              stack << {name, candidate + 1, 0}
            end
          else
            active.delete(name)
            done << name
          end
        end
      end
    end
  end
end
