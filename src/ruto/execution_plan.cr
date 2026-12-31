require "./task"
require "./style"

module Ruto
  record Selection, task : Task, executable : String?, rejected : Array(String),
    arguments : Array(String)? = nil, forced : Bool = false

  class ExecutionPlan
    getter steps = [] of Selection

    def initialize(roots : Array(String), selected : Hash(String, Task), & : Task -> Selection)
      # All roots share one visit set, including tasks requested both directly
      # and as dependencies. Only walk the candidates on the chosen routes.
      seen = Set(String).new
      roots.each do |root|
        next unless seen.add?(root)
        stack = [{selected[root], 0}]
        while frame = stack.pop?
          task, index = frame
          if dependency = task.dependencies[index]?
            stack << {task, index + 1}
            stack << {selected[dependency], 0} if seen.add?(dependency)
          else
            @steps << yield task
          end
        end
      end
    end

    def preview(io : IO) : Nil
      style = Style.new(io)
      io.puts "#{style.accent("Dry run")} (no commands executed)"
      steps.each_with_index(1) do |step, number|
        task = step.task
        step.rejected.each { |reason| io.puts "   #{style.warning("rejected")} #{reason}" }
        reason = step.executable.try { |path| "found #{path}" } || "no PATH condition"
        reason = "forced by --using #{task.condition}, #{reason}" if step.forced
        unless task.dependencies.empty?
          reason += ", dependencies available: #{task.dependencies.join(", ")}"
        end
        io.puts "#{number}. #{style.task(task)} - #{reason}"
        if arguments = step.arguments
          io.puts "   arguments: #{Process.quote(arguments)}"
        end
        if check = task.check
          io.puts "   #{style.warning("?")} #{check.text} (unknown, run body only if nonzero)"
        end
        task.commands.each { |command| io.puts "   #{style.accent("$")} #{command.text}" }
      end
    end
  end
end
