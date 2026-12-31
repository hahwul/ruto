require "option_parser"
require "./project_file"
require "./resolver"
require "./executor"
require "./linter"
require "./completions"

module Ruto
  VERSION = "0.1.0"

  class CLI
    @error_prefix : String
    @file : String?
    @using_tool : String?
    @mode : Symbol?
    @dry_run = false
    @targets = [] of String
    @arguments = [] of String

    def initialize(@output : IO = STDOUT, @error : IO = STDERR)
      @style = Style.new(@output)
      @error_prefix = Style.new(@error).error("ruto:").to_s
    end

    def self.run(args : Array(String)) : Int32
      if args.first? == "--complete"
        Completions.suggest(args[1..])
        return 0
      end
      new.run(args)
    end

    def run(args : Array(String)) : Int32
      options = parse(args)
      case @mode
      when :help
        @output.puts options
        return 0
      when :version
        @output.puts "#{@style.accent("ruto")} #{VERSION}"
        return 0
      when :completions
        @output.puts Completions.script(@targets.first)
        return 0
      end

      ProjectFile.open(@file) do |file, path|
        if @mode == :list
          entries = File.open(file) { |io| Parser.listing(io, path) }
          width = entries.keys.max_of?(&.size) || 0
          entries.each do |name, doc|
            if doc
              padding = " " * (width - name.size + 2)
              @output.puts "#{@style.accent(name)}#{padding}#{doc}"
            else
              @output.puts @style.accent(name)
            end
          end
          return 0
        end
        tasks = File.open(file) { |io| Parser.parse(io, path) }
        dispatch(tasks)
      end
    rescue ex : Error
      @error.puts "#{@error_prefix} #{ex.message}"
      2
    end

    private def parse(args : Array(String)) : OptionParser
      separator = args.index("--")
      @arguments = args[(separator + 1)..] if separator
      @targets = separator ? args[0...separator] : args.dup
      parser = OptionParser.parse(@targets) do |opts|
        opts.banner = <<-HELP
          #{@style.accent("Ruto")} - One task, many ways.

          #{@style.accent("Usage:")}
            ruto                              List task names and descriptions
            ruto [OPTIONS] TASK... [-- ARGS]  Pass ARGS to the last named task
            ruto --dry-run TASK...            Preview the complete plan
            ruto --show TASK                  Inspect every candidate
            ruto --completions SHELL          Print a bash, zsh, or fish completion script

          #{@style.accent("Options:")}
          HELP
        opts.on("-f FILE", "--file FILE", "Use FILE instead of searching upwards") do |file|
          raise Error.new("missing file name. Use -f FILE or -f ./-name") if file.empty? || file.starts_with?('-')
          @file = file
        end
        opts.on("--using TOOL", "Require [TOOL] on each requested task") do |tool|
          raise Error.new("missing tool name. Use --using TOOL") if tool.empty? || tool.starts_with?('-')
          @using_tool = tool
        end
        opts.on("--dry-run", "Show choices and commands without executing them") { @dry_run = true }
        opts.on("-l", "--list", "List task names and descriptions (default)") { mode(:list) }
        opts.on("--show", "Show candidate availability, checks, and commands") { mode(:show) }
        opts.on("--doctor", "Report tool and task availability") { mode(:doctor) }
        opts.on("--lint", "Check every candidate independently of PATH") { mode(:lint) }
        opts.on("--completions", "Print shell completions") { mode(:completions) }
        opts.on("-h", "--help", "Show usage") { mode(:help) }
        opts.on("-v", "--version", "Print the version") { mode(:version) }
        opts.invalid_option do |flag|
          hint = Ruto.suggestion(flag, Completions::OPTIONS)
          raise Error.new("unknown option '#{flag}'.#{hint} Run 'ruto --help' for usage")
        end
        opts.missing_option { |flag| raise Error.new("missing value for '#{flag}'. Run 'ruto --help' for usage") }
      end
      if @mode
        if @dry_run || @using_tool || separator
          raise Error.new("execution options require a task invocation. Run 'ruto --help' for usage")
        end
        case @mode
        when :show
          raise Error.new("Usage: ruto --show TASK") unless @targets.size == 1
        when :completions
          raise Error.new("Usage: ruto --completions SHELL") unless @targets.size == 1
        else
          raise Error.new("unexpected arguments. Run 'ruto --help' for usage") unless @targets.empty?
        end
      elsif @targets.empty?
        if @dry_run || @using_tool || separator
          raise Error.new("expected at least one task. Run 'ruto --help' for usage")
        end
        @mode = :list
      end
      parser
    end

    private def mode(value : Symbol) : Nil
      raise Error.new("choose one action. Run 'ruto --help' for usage") if @mode
      @mode = value
    end

    private def dispatch(tasks : Array(Task)) : Int32
      case @mode
      when :lint
        problems = Linter.new(tasks).issues
        unless problems.empty?
          problems.each { |problem| @error.puts "#{@error_prefix} #{problem}" }
          return 2
        end
        @output.puts @style.success("No issues found.")
      when :show
        return show(Resolver.new(tasks), @targets.first)
      when :doctor
        return doctor(tasks)
      else
        plan = Resolver.new(tasks).resolve(@targets, @using_tool, @arguments)
        return Executor.run(plan, @error) unless @dry_run
        plan.preview(@output)
      end
      0
    end

    private def show(resolver : Resolver, name : String) : Int32
      invalid = false
      selected = false
      index = 0
      resolver.each_candidate(name) do |task, blockers, error|
        invalid ||= error
        index += 1
        @output.puts "#{index}. #{@style.task(task)}"
        @output.puts "   #{task.doc}" if task.doc
        @output.puts "   Requires: #{task.dependencies.join(", ")}" unless task.dependencies.empty?
        status = if error
                   @style.error("invalid")
                 elsif !blockers.empty?
                   @style.warning("unavailable")
                 elsif !selected && !invalid
                   selected = true
                   @style.success("available (selected)")
                 else
                   @style.success("available")
                 end
        @output.puts "   Status: #{status}"
        blockers.each { |blocker| @output.puts "   Reason: #{blocker}" }
        if check = task.check
          @output.puts "   #{@style.warning("?")} #{check.text} (unknown)"
        end
        task.commands.each { |command| @output.puts "   #{@style.accent("$")} #{command.text}" }
      end
      invalid ? 2 : 0
    end

    private def doctor(tasks : Array(Task)) : Int32
      resolver = Resolver.new(tasks)
      invalid = false
      blocked = false
      statuses = String.build do |io|
        resolver.each_status do |name, task, error|
          io << "  " << @style.accent(name) << "  "
          if error
            invalid = true
            io << @style.error("invalid") << " - " << error
          elsif task
            io << @style.success("available")
            io << " via " << task.condition if task.condition
          else
            blocked = true
            io << @style.warning("unavailable")
          end
          io << '\n'
        end
      end
      @output.puts @style.accent("Tools")
      tasks.compact_map(&.condition).uniq.each do |tool|
        path = resolver.executable(tool)
        status = path ? "#{@style.success("available")} (#{path})" : @style.warning("missing")
        @output.puts "  #{tool}  #{status}"
      end
      @output.puts "\n#{@style.accent("Tasks")}"
      @output.print statuses
      @output.puts "\nRun 'ruto --show TASK' to inspect unavailable candidates." if blocked
      invalid ? 2 : 0
    end
  end
end
