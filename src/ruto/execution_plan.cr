require "./task"
require "./style"

module Ruto
  record Selection, task : Task, executable : String?, rejected : Array(String),
    arguments : Array(String)? = nil, forced : String? = nil do
    def reason(separator = ", ") : String
      return "no PATH condition" if !forced && task.conditions.empty? && task.dependencies.empty?
      details = [] of String
      details << "forced by --using #{forced}" if forced
      if task.conditions.empty?
        details << "no PATH condition"
      else
        details << "OS matches #{task.os}" if task.os
        task.each_file { |file| details << "found file #{file}" }
        details << "found #{executable}" if executable
      end
      details << "dependencies available: #{task.dependencies.join(", ")}" unless task.dependencies.empty?
      details.join(separator)
    end
  end

  class ExecutionPlan
    getter roots : Array(String)
    getter steps : Array(Selection)

    def initialize(@roots : Array(String), selected : Hash(String, Task), *, ordered = false, & : Task -> Selection)
      if ordered
        @steps = Array(Selection).new(selected.size)
        selected.each_value { |task| @steps << yield task }
        return
      end

      # Rejected routes may have already visited runnable prerequisites.
      # Walk only the winning edges to recover their actual execution order.
      @steps = [] of Selection
      seen = Set(String).new
      @roots.each do |root|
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

    def preview(io : IO, *, simulation = nil, directory = nil) : Nil
      style = Style.new(io)
      command_prefix = style.command_prefix
      style.report(io, "Dry run", style.muted("(no commands executed)"), simulation: simulation, directory: directory)
      steps.each_with_index(1) do |step, number|
        task = step.task
        step.rejected.each { |reason| io.puts "   #{style.warning("rejected")} #{reason}" }
        io << number << ". " << style.task(task) << "\n   " << step.reason("\n   ") << '\n'
        if arguments = step.arguments
          io.puts "   arguments: #{Process.quote(arguments)}"
        end
        if check = task.check
          io.puts "   #{style.warning("?")} #{check.text} (unknown, run body only if nonzero)"
        end
        task.each_command { |command| io << command_prefix << command.text << '\n' }
      end
    end
  end
end
