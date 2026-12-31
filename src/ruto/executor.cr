require "./execution_plan"
require "./profile"
require "./shell"

module Ruto
  class Executor
    {% unless flag?(:win32) %}
      private SIGNALS = {Signal::INT, Signal::TERM, Signal::HUP}
    {% end %}

    @child : Process?
    @cancelled : Signal?
    @profile : Profile?

    def initialize(@log : IO = STDERR, @quiet = false, @verbose = false, *, invocation_dir : String = Dir.current, profile = false)
      @style = Style.new(@log)
      @profile = Profile.new if profile
      # A task may need to interpret a caller-relative path. Keep its argv
      # literal and give every child the original directory without mutating ENV.
      @shell = Shell.new({"RUTO_INVOCATION_DIR" => invocation_dir})
    end

    def self.run(plan : ExecutionPlan, log : IO = STDERR, quiet = false, verbose = false, *, invocation_dir : String = Dir.current, profile = false) : Int32
      executor = new(log, quiet, verbose, invocation_dir: invocation_dir, profile: profile)
      {% if flag?(:win32) %}
        # Windows delivers console interrupts directly to the foreground
        # process group. Crystal does not implement POSIX traps here.
        executor.run(plan)
      {% else %}
        previous = SIGNALS.map(&.trap_handler?)
        begin
          SIGNALS.each { |signal| signal.trap { |received| executor.cancel(received) } }
          executor.run(plan)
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
      started = Time.instant if @verbose || @profile
      plan.steps.each do |step|
        result = run_step(step)
        return result unless result.zero?
      end
      0
    ensure
      if started
        total = Time.instant - started
        timing("total", total) if @verbose
        @profile.try &.report(@log, @style, total)
      end
    end

    private def run_step(step : Selection) : Int32
      task = step.task
      started = Time.instant if @verbose || @profile
      if @verbose
        step.rejected.each { |reason| @log.puts "ruto: #{@style.warning("rejected")} #{reason}" }
        @log.puts "ruto: #{@style.task(task)} - #{step.reason}"
      elsif !@quiet
        @log.puts "ruto: #{@style.task(task)}"
      end
      if check = task.check
        @log.puts "   ? #{check.text}" if @verbose
        status = shell(check, step.arguments)
        unless code = status.exit_code?
          return failed(task, check, status)
        end
        if code.zero?
          outcome = :skipped
          @log.puts "ruto: skipping #{task.name} (#{@style.success("check passed")})" unless @quiet
          return 0
        end
        @log.puts "ruto: running #{task.name} (#{@style.warning("check exited #{code}")})" unless @quiet
      end
      task.commands.each do |command|
        @log.puts "   $ #{command.text}" if @verbose
        status = shell(command, step.arguments)
        return failed(task, command, status) unless status.success?
      end
      outcome = :completed
      0
    ensure
      if started
        elapsed = Time.instant - started
        timing(step.task.name, elapsed) if @verbose
        @profile.try &.record(step.task.name, elapsed, outcome || :failed)
      end
    end

    private def timing(name, elapsed : Time::Span) : Nil
      @log.puts "ruto: #{name} took %.2f ms" % elapsed.total_milliseconds
    end

    private def failed(task : Task, command : Command, status : Process::Status) : Int32
      signal = status.exit_signal?
      code = signal ? 128 + signal.value : status.exit_code
      detail = signal ? " (SIG#{signal})" : ""
      failure = @style.error("failed with exit code #{code}#{detail}")
      @log.puts "ruto: #{command.location}: '#{task.label}' #{failure}"
      code
    end

    private def shell(command : Command, arguments : Array(String)?) : Process::Status
      if signal = @cancelled
        return Process::Status[signal]
      end
      # The word following the command becomes $0. Pass all user values
      # separately as $1... so the shell never parses them as source text.
      argv = ["-c", "--", command.text]
      argv.push("/bin/sh").concat(arguments) if arguments
      child = @shell.start(argv)
      @child = child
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
