require "./execution_plan"

module Ruto
  # Only the winning routes in the validated plan participate. Count every edge
  # in both directions so repeated references release a task exactly once.
  class Jobs
    @ready = Deque(Selection).new
    @remaining = {} of String => Int32
    @dependents = {} of String => Array(Selection)

    def initialize(plan : ExecutionPlan)
      plan.steps.each do |step|
        dependencies = step.task.dependencies
        @remaining[step.task.name] = dependencies.size
        @ready << step if dependencies.empty?
        dependencies.each do |name|
          (@dependents[name] ||= [] of Selection) << step
        end
      end
    end

    def next? : Selection?
      @ready.shift?
    end

    def complete(name : String) : Nil
      return unless dependents = @dependents[name]?
      dependents.each do |step|
        count = @remaining[step.task.name] -= 1
        @ready << step if count.zero?
      end
    end

    def self.limit(value : String) : Int32?
      return unless value.each_char.all?(&.ascii_number?)
      value.to_i?.try { |n| n if n > 0 }
    end
  end
end
