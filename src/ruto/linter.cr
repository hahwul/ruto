require "./task"

module Ruto
  # Lint every declaration, including routes this machine will never choose.
  class Linter
    @candidates : Hash(String, Array(Task))

    @aliases = {} of String => String

    def initialize(tasks : Array(Task))
      @candidates = Task.by_name(tasks, @aliases)
    end

    def issues : Array(String)
      problems = [] of String
      hints = {} of String => String
      @candidates.each_value do |variants|
        earlier = {} of String? => Array(Int32) if variants.size > 1
        variants.each_with_index do |task, index|
          seen = Set(String).new if task.dependencies.size > 1
          task.dependencies.each do |dep|
            if seen && !seen.add?(dep)
              problems << "#{task.location}: duplicate dependency '#{dep}' in '#{task.label}'"
            elsif !@candidates.has_key?(dep)
              hint = Ruto.dependency_hint(dep, @candidates, @aliases, hints)
              problems << "#{task.location}: undefined task '#{dep}' required by '#{task.name}'.#{hint}"
            end
          end
          if earlier && (shadow = index_candidate(earlier, variants, index, seen || task.dependencies))
            problems << "#{task.location}: unreachable candidate '#{task.label}'. " \
                        "#{shadow.description} takes precedence whenever this candidate can run"
          end
        end
      end
      Ruto.dependency_order(@candidates, @candidates.each_key) do |task, path|
        problems << "#{task.location}: potential circular dependency: #{path}"
      end
      problems
    end

    # Store each viable candidate under one requirement, choosing the shortest
    # bucket so a common tool doesn't force a scan of every earlier variant.
    # A subset must be in one of the current buckets or have no requirements.
    private def index_candidate(earlier : Hash(String?, Array(Int32)), variants : Array(Task),
                                index : Int32, dependencies : Set(String) | Array(String)) : Task?
      task = variants[index]
      conditions = task.conditions.size > 4 ? task.conditions.to_set : task.conditions
      winner = earlier[nil]?.try(&.first) || index
      shortest = nil
      length = Int32::MAX
      {task.conditions, task.dependencies}.each do |requirements|
        requirements.each do |key|
          bucket = earlier[key]?
          size = bucket.try(&.size) || 0
          if size < length
            shortest, length = key, size
          end
          next unless bucket
          bucket.each do |i|
            break if i >= winner
            prior = variants[i]
            next unless prior.conditions.all? { |condition| conditions.includes?(condition) }
            next unless prior.dependencies.all? { |dep| dependencies.includes?(dep) }
            winner = i
            break
          end
        end
      end
      return variants[winner] if winner < index

      earlier.put_if_absent(shortest) { Array(Int32).new(1) } << index
      nil
    end
  end
end
