require "./execution_plan"
require "./profile"
require "./shell"
require "./jobs"
require "./job_output"

module Ruto
  class Executor
    {% unless flag?(:win32) %}
      private SIGNALS = {Signal::INT, Signal::TERM, Signal::HUP}
    {% end %}

    private INDENT = " " * (Style::PREFIX.size + Style::LABEL_WIDTH + 2)

    @children = Set(Process).new
    @output : JobOutput?
    @failure : Int32 | Exception | Nil
    @after_child = false
    getter cancelled : Signal?
    @profile : Profile?

    def initialize(@log : IO = STDERR, @quiet = false, @verbose = false, *, invocation_dir : String = Dir.current, profile = false, @jobs = 1)
      @style = Style.new(@log)
      @prefix = @style.prefix
      @profiling = profile
      @output = JobOutput.new(@log) if @jobs > 1
      # A task may need to interpret a caller-relative path. Keep its argv
      # literal and give every child the original directory without mutating ENV.
      @shell = Shell.new({"RUTO_INVOCATION_DIR" => invocation_dir}, parallel: @jobs > 1)
    end

    def self.run(plan : ExecutionPlan, log : IO = STDERR, quiet = false, verbose = false, *, invocation_dir : String = Dir.current, profile = false, jobs = 1) : Int32
      executor = new(log, quiet, verbose, invocation_dir: invocation_dir, profile: profile, jobs: jobs)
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
      @children.each { |child| forward(child, signal) }
    end

    private def forward(child, signal) : Nil
      @shell.signal(child, signal)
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
      if @jobs > 1
        result = run_parallel(plan)
        return result unless result.zero?
      else
        plan.steps.each do |step|
          result = run_step(step)
          return result unless result.zero?
        end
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

    # Only this fiber changes the ready queue. On failure, drain every task
    # already started, including its remaining commands, before returning.
    private def run_parallel(plan : ExecutionPlan) : Int32
      @failure = nil
      jobs = Jobs.new(plan)
      finished = Channel(String).new
      active = 0
      loop do
        while active < @jobs && !@failure && !@cancelled
          step = jobs.next?
          break unless step
          active += 1
          spawn run_job(step, finished)
        end
        break if active.zero?
        name = finished.receive
        active -= 1
        jobs.complete(name) unless @failure || @cancelled
      end
      if signal = @cancelled
        return 128 + signal.value
      end
      failure = @failure
      raise failure if failure.is_a?(Exception)
      failure || 0
    end

    private def run_job(step : Selection, finished : Channel(String)) : Nil
      run_step(step)
    rescue ex
      @failure ||= ex
    ensure
      finished.send(step.task.name)
    end

    def check_syntax(task : Task) : Nil
      task.check.try { |check| parse_line(task, check, "check") }
      task.each_command { |command| parse_line(task, command, "command") }
    end

    private def parse_line(task, command, kind) : Nil
      shell(task, command, nil, syntax_only: true) do |status|
        return if status.success? || @cancelled
        raise Error.new("#{command.location}: shell syntax check failed for #{kind} of '#{task.name}'")
      end
    end

    private def run_step(step : Selection) : Int32
      task = step.task
      started = Time.instant if @verbose || @profile
      announce(step) unless @quiet
      if check = task.check
        detail(task, "#{INDENT}#{@style.warning("?")} #{check.text}") if @verbose
        code = shell(task, check, step.arguments) do |status|
          status.exit_code? || return failed(task, check, status)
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
          detail(task, "#{INDENT}#{@style.accent("$")} #{command.text}")
        end
        shell(task, command, step.arguments) do |status|
          return failed(task, command, status) unless status.success?
        end
      end
      outcome = :completed
      0
    ensure
      if started
        elapsed = Time.instant - started
        progress("Time", Style.duration(elapsed.total_milliseconds), task) if @verbose
        @profile.try &.record(step.task.name, elapsed, outcome || :failed)
      end
    end

    # Inherited streams leave the cursor position unknown. Separate the next
    # Ruto line, never two child writes or a quiet task's trailing output.
    private def separate_output(*, summary = false) : Nil
      @log.puts if @after_child || summary
      @after_child = false
    end

    private def detail(task : Task?, text : String) : Nil
      if output = @output
        if task
          text.each_line { |line| output.write(@log, "[#{task.name}] #{line}") }
        else
          output.write(@log, text)
        end
      else
        @log.puts text
      end
    end

    private def progress(word : String, message : String, task : Task? = nil) : Nil
      separate_output(summary: word == "Finished" || word == "Failed") unless @output
      detail(task, "#{@prefix}#{@style.label(word)}  #{message}")
    end

    private def announce(step : Selection) : Nil
      task = step.task
      if @verbose
        step.rejected.each { |reason| progress("Rejected", reason, task) }
      end
      label = @style.route(task)
      label += " #{@style.muted("(#{task.location})")}" if @verbose
      progress(task.check ? "Checking" : "Running", label)
      detail(task, "#{INDENT}#{@style.muted(step.reason("\n#{INDENT}"))}") if @verbose
    end

    private def failed(task : Task, command : Command, status : Process::Status) : Int32
      signal = status.exit_signal?
      code = signal ? 128 + signal.value : status.exit_code
      # Stop scheduling as soon as wait returns. Descendants can still be
      # holding the output pipes open when their shell fails.
      @failure ||= code if @output
      detail = signal ? ", SIG#{signal}" : ""
      progress("Failed", "#{@style.route(task)} (exit #{code}#{detail})")
      detail(task, "#{INDENT}#{@style.muted(command.location)}")
      code
    end

    private def shell(task : Task, command : Command, arguments : Array(String)?, *, syntax_only = false, &)
      if signal = @cancelled
        return yield Process::Status[signal]
      end
      # The word following the command becomes $0. Pass all user values
      # separately as $1... so the shell never parses them as source text.
      argv = [syntax_only ? "-nc" : "-c", "--", command.text]
      argv.push("/bin/sh").concat(arguments) if arguments
      child = nil
      if (output = @output) && !syntax_only
        output.capture(task.name) do |stdout, stderr|
          child = @shell.start(argv, stdout, stderr)
          yield wait_for(child)
        end
      else
        @after_child = true unless syntax_only
        child = @shell.start(argv)
        yield wait_for(child)
      end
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
      # Keep the group reachable until its output pipes have closed.
      @children.delete(child) if child
    end

    private def wait_for(child : Process) : Process::Status
      @children << child
      # Shell startup can yield before we have a child handle to signal.
      if pending = @cancelled
        forward(child, pending)
      end
      status = child.wait
      # A trap in the shell can return success after the user cancelled.
      if signal = @cancelled
        @shell.finish_cancellation(child, signal) if status.exit_signal?
        return Process::Status[signal]
      end
      status
    end
  end
end
