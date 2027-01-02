require "./task"
require "./style"

module Ruto
  record Selection, task : Task, executable : String?, rejected : Array(String),
    arguments : Array(String)? = nil, forced : String? = nil do
    def reason(separator = ", ") : String
      String.build { |io| write_reason(io, separator) }
    end

    def write_reason(io : IO, separator = ", ") : Nil
      prefix = ""
      if forced
        io << "forced by --using " << forced
        prefix = separator
      end
      if task.conditions.empty?
        io << prefix << "no PATH condition"
        prefix = separator
      else
        if os = task.os
          io << prefix << "OS matches " << os
          prefix = separator
        end
        task.each_file do |file|
          io << prefix << "found file " << file
          prefix = separator
        end
        if executable
          io << prefix << "found " << executable
          prefix = separator
        end
      end
      unless task.dependencies.empty?
        io << prefix << "dependencies available: "
        task.dependency_labels.join(io, ", ")
      end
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

      @steps = [] of Selection
      ExecutionPlan.each_task(@roots, selected) { |task| @steps << yield task }
    end

    def self.each_task(roots : Array(String), selected : Hash(String, Task), & : Task ->) : Nil
      # Rejected routes may have already visited runnable prerequisites.
      # Walk only the winning edges to recover their actual execution order.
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
            yield task
          end
        end
      end
    end

    def preview(io : IO, *, simulation = nil, directory = nil, invocation = "ruto", jobs = 1) : Nil
      style = Style.new(io)
      command_prefix = style.command_prefix
      style.report(io, "Dry run", style.muted("(no commands executed)"), simulation: simulation, directory: directory)
      if jobs > 1
        io.puts "Up to #{jobs} jobs. Each task waits for its dependencies. Completion order may vary."
        io.puts
      end
      steps.each_with_index(1) do |step, number|
        task = step.task
        step.rejected.each { |reason| io.puts "   #{style.warning("rejected")} #{reason}" }
        io << (jobs > 1 ? "- " : "#{number}. ") << style.task(task) << "\n   "
        step.write_reason(io, "\n   ")
        io.puts
        task.argument_spec.try { |spec| io.puts "   #{spec.usage(task.name, invocation, step.forced)}" }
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
