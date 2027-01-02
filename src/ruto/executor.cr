require "./execution_plan"
require "./profile"
require "./shell"

module Ruto
  class Executor
    {% unless flag?(:win32) %}
      private SIGNALS = {Signal::INT, Signal::TERM, Signal::HUP}
    {% end %}

    private INDENT = " " * (Style::PREFIX.size + Style::LABEL_WIDTH + 2)

    @child : Process?
    @after_child = false
    getter cancelled : Signal?
    @profile : Profile?

    def initialize(@log : IO = STDERR, @quiet = false, @verbose = false, *, invocation_dir : String = Dir.current, profile = false)
      @profiling = profile
      @style = Style.new(@log)
      @prefix = @style.prefix
      # A task may need to interpret a caller-relative path. Keep its argv
      # literal and give every child the original directory without mutating ENV.
      @shell = Shell.new({"RUTO_INVOCATION_DIR" => invocation_dir})
    end

    def self.run(plan : ExecutionPlan, log : IO = STDERR, quiet = false, verbose = false, *, invocation_dir : String = Dir.current, profile = false) : Int32
      executor = new(log, quiet, verbose, invocation_dir: invocation_dir, profile: profile)
      executor.with_signals { executor.run(plan) }
    end

    # Keep cancellation installed between runs as well as during a child.
    def with_signals(&)
      {% if flag?(:win32) %}
        # Windows delivers console interrupts directly to the foreground
        # process group. Crystal does not implement POSIX traps here.
        yield
      {% else %}
        previous = SIGNALS.map(&.trap_handler?)
        begin
          SIGNALS.each { |signal| signal.trap { |received| cancel(received) } }
          yield
        ensure
          SIGNALS.each_with_index do |signal, index|
            if handler = previous[index]
              signal.trap(&handler)
            else
              signal.reset
            end
          end
        end
      {% end %}
    end

    # A caller can signal Ruto directly, without signalling the foreground group.
    def cancel(signal : Signal) : Nil
      @cancelled ||= signal
      if child = @child
        @shell.signal(child, signal)
      end
    rescue ex : RuntimeError
      # The child may have exited between signal delivery and forwarding.
      raise ex unless ex.os_error == Errno::ESRCH
    end

    def run(plan : ExecutionPlan) : Int32
      # Parse each line in isolation, including bodies guarded by checks.
      # A malformed later task must never let earlier work start.
      plan.steps.each do |step|
        check_syntax(step.task)
        if signal = @cancelled
          return 128 + signal.value
        end
      end
      @profile = Profile.new if @profiling
      started = Time.instant if !@quiet || @profile
      plan.steps.each do |step|
        result = run_step(step)
        return result unless result.zero?
      end
      completed = true
      0
    ensure
      if started
        total = Time.instant - started
        if profile = @profile
          separate_output(summary: !@quiet)
          profile.report(@log, @style, total)
        elsif completed
          if @verbose || plan.steps.size > 1 || total >= 1.second
            targets = @style.task_name(plan.roots.join(", "))
            progress("Finished", "#{targets} in #{Style.duration(total.total_milliseconds)}")
          end
        elsif @verbose
          progress("Total", Style.duration(total.total_milliseconds))
        end
      end
    end

    def check_syntax(task : Task) : Nil
      task.check.try { |check| parse_line(task, check, "check") }
      task.each_command { |command| parse_line(task, command, "command") }
    end

    private def parse_line(task, command, kind) : Nil
      status = shell(command, nil, syntax_only: true)
      return if status.success? || @cancelled
      raise Error.new("#{command.location}: shell syntax check failed for #{kind} of '#{task.name}'")
    end

    private def run_step(step : Selection) : Int32
      task = step.task
      started = Time.instant if @verbose || @profile
      announce(step) unless @quiet
      if check = task.check
        @log.puts "#{INDENT}#{@style.warning("?")} #{check.text}" if @verbose
        status = shell(check, step.arguments)
        unless code = status.exit_code?
          return failed(task, check, status)
        end
        if code.zero?
          outcome = :skipped
          progress("Skipped", "#{@style.task_name(task.name)} #{@style.muted("(check passed)")}") unless @quiet
          return 0
        end
        unless @quiet
          detail = @verbose ? " #{@style.muted("(check exited #{code})")}" : ""
          progress("Running", "#{@style.route(task)}#{detail}")
        end
      end
      task.each_command do |command|
        if @verbose
          separate_output
          @log.puts "#{INDENT}#{@style.accent("$")} #{command.text}"
        end
        status = shell(command, step.arguments)
        return failed(task, command, status) unless status.success?
      end
      outcome = :completed
      0
    ensure
      if started
        elapsed = Time.instant - started
        progress("Time", Style.duration(elapsed.total_milliseconds)) if @verbose
        @profile.try &.record(step.task.name, elapsed, outcome || :failed)
      end
    end

    # Inherited streams leave the cursor position unknown. Separate the next
    # Ruto line, never two child writes or a quiet task's trailing output.
    private def separate_output(*, summary = false) : Nil
      @log.puts if @after_child || summary
      @after_child = false
    end

    private def progress(word : String, message : String) : Nil
      separate_output(summary: word == "Finished" || word == "Failed")
      @log.puts "#{@prefix}#{@style.label(word)}  #{message}"
    end

    private def announce(step : Selection) : Nil
      task = step.task
      if @verbose
        step.rejected.each { |reason| progress("Rejected", reason) }
      end
      label = @style.route(task)
      label += " #{@style.muted("(#{task.location})")}" if @verbose
      progress(task.check ? "Checking" : "Running", label)
      @log.puts "#{INDENT}#{@style.muted(step.reason("\n#{INDENT}"))}" if @verbose
    end

    private def failed(task : Task, command : Command, status : Process::Status) : Int32
      signal = status.exit_signal?
      code = signal ? 128 + signal.value : status.exit_code
      detail = signal ? ", SIG#{signal}" : ""
      progress("Failed", "#{@style.route(task)} (exit #{code}#{detail})")
      @log.puts "#{INDENT}#{@style.muted(command.location)}"
      code
    end

    private def shell(command : Command, arguments : Array(String)?, *, syntax_only = false) : Process::Status
      if signal = @cancelled
        return Process::Status[signal]
      end
      # The word following the command becomes $0. Pass all user values
      # separately as $1... so the shell never parses them as source text.
      argv = [syntax_only ? "-nc" : "-c", "--", command.text]
      argv.push("/bin/sh").concat(arguments) if arguments
      child = @shell.start(argv)
      @child = child
      @after_child = true unless syntax_only
      # Shell startup can yield before we have a child handle to signal.
      if pending = @cancelled
        cancel(pending)
      end
      status = child.wait
      # A trap in the shell can return success after the user cancelled.
      if signal = @cancelled
        @shell.finish_cancellation(child, signal) if status.exit_signal?
        return Process::Status[signal]
      end
      status
    rescue ex : IO::Error
      if ex.os_error == Errno::E2BIG
        raise Error.new("#{command.location}: command or environment too large for /bin/sh. " \
                        "Move the command into a script or reduce the environment")
      end
      raise Error.new("#{command.location}: could not run /bin/sh: #{ex.message}")
    rescue ex : RuntimeError
      # Crystal reports a failed fork as a RuntimeError carrying errno.
      raise ex unless ex.os_error
      raise Error.new("#{command.location}: process error: #{ex.message}")
    ensure
      @child = nil
    end
  end
end
