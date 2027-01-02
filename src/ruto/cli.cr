require "option_parser"
require "json"
require "./project_file"
require "./tree"
require "./simulator"
require "./graph"
require "./inspector"
require "./resolver"
require "./executor"
require "./watcher"
require "./linter"
require "./completions"

module Ruto
  VERSION = "0.2.0"

  class CLI
    @error_style : Style
    @file : String?
    @using_tool : String?
    @group : String?
    @format : String?
    @mode : Symbol?
    @dry_run = false
    @all = false
    @quiet = false
    @verbose = false
    @profile = false
    @watch = false
    @jobs : Int32?
    @json = false
    @check = false
    @check_shell = false
    @simulate : Set(String)?
    @without : Set(String)?
    @targets = [] of String
    @arguments = [] of String

    def initialize(@output : IO = STDOUT, @error : IO = STDERR)
      @style = Style.new(@output)
      @error_style = Style.new(@error)
    end

    def self.run(args : Array(String)) : Int32
      if args.first?.in?("--complete", "--complete-docs")
        return 0 unless args.all?(&.valid_encoding?)
        Completions.suggest(args[1..], docs: args.first == "--complete-docs")
        return 0
      end
      new.run(args)
    end

    def run(args : Array(String)) : Int32
      options = parse(args)
      case @mode
      when :init
        path = ProjectFile.init(@file)
        @output.puts "#{@style.heading("Created", path)}. Try running\n  #{Ruto.invocation(@file)} hello"
        return 0
      when :help
        @output.puts options
        return 0
      when :version
        @output.puts "#{@style.brand} #{VERSION}"
        return 0
      when :completions
        @output.puts Completions.script(@targets.first)
        return 0
      end

      ProjectFile.open(@file) do |file, path, invocation_dir|
        return watch(file, path, invocation_dir) if @watch
        if @mode == :fmt
          changed = ProjectFile.format(file, path, @check)
          @output.puts changed ? @style.heading("Formatted", path) : @style.heading("Checked", "#{path} is already formatted.")
          return 0
        end
        if @mode == :groups
          names = File.open(file) { |io| Parser.group_names(io, path) }
          if @json
            names.to_json(@output)
            @output.puts
          else
            names.each_with_index { |name, index| @output.puts @style.group(name, index) }
          end
          return 0
        end
        # An ancestor's directory name need not be UTF-8 on Unix, even
        # when every argument and the Rutofile itself are valid text.
        if (@json || @mode == :web) && !path.valid_encoding?
          option = @json ? "--json" : "--web"
          raise Error.new("#{option} requires a UTF-8 Rutofile path. Use -f with a relative path")
        end
        if @mode == :list
          list = File.open(file) { |io| Parser.listing(io, path, include_commands: @json) }
          print_list(list, path)
          return 0
        end
        include_commands = case @mode
                           when :show                        then @targets.first
                           when :lint                        then @check_shell
                           when :tree, :graph, :doctor, :why then false
                           else                                   true
                           end
        include_docs = @json || @mode.in?(:show, :why) || (@mode == :doctor && !@targets.empty?)
        tasks = File.open(file) do |io|
          Parser.parse(io, path, include_commands: include_commands, include_docs: include_docs)
        end
        if tasks.empty? && @mode != :lint && !(@mode == :doctor && @json && @targets.empty?)
          hint = ProjectFile.empty_hint(path)
          raise Error.new(hint) unless @mode == :doctor && @targets.empty?
          @output.puts @style.heading("Doctor", hint)
          return 0
        end
        dispatch(tasks, invocation_dir)
      end
    rescue ex : Error
      report(ex)
      2
    end

    private def report(ex : Error) : Nil
      @output.flush unless @output.closed?
      if !@json && ex.is_a?(UsageError)
        diagnostic(ex.problem)
        indent = Style::SUBTITLE_INDENT
        @error.puts "\n#{indent}#{@error_style.accent(ex.suggestion)}" unless ex.suggestion.empty?
        @error.puts "\n#{indent}#{ex.advice}"
        @error.puts "#{indent}  #{ex.command}" if ex.command
      else
        diagnostic(ex.message)
      end
    end

    private def diagnostic(message) : Nil
      @error.puts @json ? "#{@error_style.error("ruto:")} #{message}" : @error_style.heading("Error", message)
    end

    private def print_list(list : TaskList, path : String) : Nil
      if (group = @group) && !list.groups.includes?(group)
        raise UsageError.new("unknown group '#{group}'", "To list groups, run",
          Ruto.suggestion(group, list.groups), "#{Ruto.invocation(@file)} --groups")
      end
      return Inspector.list_json(list, @output, @group, invocation: Ruto.invocation(@file)) if @json
      diagnostic(ProjectFile.empty_hint(path)) if list.descriptions.empty? && !list.has_private?
      # Filtering should keep the group's color from the full listing.
      group_index = @group.try { |name| list.groups.index!(name) } || 0
      first = true
      list.each_section(@group) do |label, names|
        @output.puts unless first
        first = false
        if label
          @output.puts @style.group("[#{label}]", group_index)
          group_index += 1
        end
        indent = label ? "  " : ""
        labels = list.labels(names)
        width = Style.column_width(labels)
        padding = (" " * (width + 2)).to_slice
        names.each_with_index do |name, i|
          text = labels[i]
          @output << indent << @style.accent(text)
          if doc = list.descriptions[name]
            @output.write(padding[Math.min(width, text.size)..])
            @output << doc
          end
          @output.puts
          list.each_choice(name) do |condition, choice|
            @output << indent
            @output.write(padding)
            @output << @style.condition("[#{condition}]") << ' ' if condition
            @output << @style.muted("$#{choice.position}") << "  "
            @output << (choice.required ? '<' : '[')
            choice.values.join(@output, " | ")
            @output.puts(choice.required ? '>' : ']')
          end
        end
      end
    end

    private def parse(args : Array(String)) : OptionParser
      separator = args.index("--")
      @arguments = args[(separator + 1)..] if separator
      @targets = separator ? args[0...separator] : args.dup
      # Unix argv may contain arbitrary bytes. Regex matching and quoted
      # diagnostics require UTF-8, but actual shell arguments stay literal.
      unless @targets.all?(&.valid_encoding?)
        raise Error.new("expected UTF-8 text in Ruto options and task names")
      end
      parser = OptionParser.parse(@targets) do |opts|
        opts.banner = <<-HELP
          #{@style.brand("Ruto")} - One task, many ways.

          #{@style.accent("Usage:")}
            ruto                              List tasks, descriptions and argument choices
            ruto --group NAME                 List tasks in one group
            ruto [OPTIONS] TASK... [-- ARGS]  Pass ARGS to the last named task
            ruto --watch TASK... [-- ARGS]    Rerun when inputs change
            ruto --profile TASK...            Run tasks and summarize timings
            ruto --dry-run TASK... [--json]   Preview the complete plan
            ruto --why TASK [--tools TOOLS]   Explain the selected route
            ruto --tree [--all] TASK          View dependencies or every candidate
            ruto --web [TASK]                 Simulate routes in a local browser
            ruto --graph [--all] TASK         Export a dependency diagram
            ruto --show TASK                  Inspect every candidate
            ruto --doctor [TASK] [--json]     Diagnose the project or one task
            ruto --completions SHELL          Print a bash, zsh, or fish completion script

          #{@style.accent("Options:")}
          HELP
        opts.on("-f FILE", "--file FILE", "Use FILE instead of searching upwards") do |file|
          raise Error.new("missing file name. Use -f FILE or -f ./-name") if file.empty? || file.starts_with?('-')
          raise Error.new("conflicting files. Pass one file with -f FILE") if @file && @file != file
          @file = file
        end
        opts.on("--using TOOL", "Require [TOOL] on each requested task") do |tool|
          raise Error.new("missing tool name. Use --using TOOL") if tool.empty? || tool.starts_with?('-')
          raise Error.new("--using expects one executable name") unless Parser.valid_name?(tool)
          raise Error.new("conflicting --using options. Choose one executable") if @using_tool && @using_tool != tool
          @using_tool = tool
        end
        opts.on("-j N", "--jobs N", "Run up to N ready tasks at once (default 1)") do |value|
          limit = Jobs.limit(value) || raise Error.new("--jobs expects a positive integer")
          raise Error.new("conflicting --jobs options. Choose one limit") if @jobs && @jobs != limit
          @jobs = limit
        end
        opts.on("--dry-run", "Show choices and commands without executing them") { @dry_run = true }
        opts.on("--why", "Explain the first runnable route and earlier rejections") { mode(:why) }
        opts.on("--tools TOOLS", "Simulate only these comma-separated tools (preview only)") do |s|
          raise Error.new("pass one comma-separated list to --tools") if @simulate
          @simulate = s.empty? ? Set(String).new : Parser.tool_list(s)
        end
        opts.on("--without TOOLS", "Ignore these PATH tools (preview only)") { |s| (@without ||= Set(String).new).concat(Parser.tool_list(s)) }
        opts.on("--tree", "Print the selected dependency tree") { mode(:tree) }
        opts.on("--web", "Serve a read-only route simulator on localhost") { mode(:web) }
        opts.on("--graph", "Export the selected dependency graph") { mode(:graph) }
        opts.on("--format FORMAT", "Graph format: mermaid (default), dot, or html") do |format|
          raise Error.new("pass one --format with --graph") if @format
          raise Error.new("--format expects mermaid, dot, or html") unless Graph::FORMATS.includes?(format)
          @format = format
        end
        opts.on("--all", "Show every candidate with --tree or --graph") { @all = true }
        opts.on("--init", "Create a two-line Rutofile without overwriting files") { mode(:init) }
        opts.on("--fmt", "Format the Rutofile") { mode(:fmt) }
        opts.on("--check", "Check formatting with --fmt without writing") { @check = true }
        opts.on("-q", "--quiet", "Hide progress but keep task output and errors") { @quiet = true }
        opts.on("--verbose", "Show choices, commands, and elapsed time") { @verbose = true }
        opts.on("--watch", "Run now and again on changes to @watch files or the Rutofile") { @watch = true }
        opts.on("--profile", "Report task times and total execution time on stderr") { @profile = true }
        opts.on("--json", "Print listings, --dry-run or --doctor as JSON") { @json = true }
        opts.on("-l", "--list", "List tasks, aliases, descriptions and argument choices (default)") { mode(:list) }
        opts.on("--groups", "List group names in declaration order") { mode(:groups) }
        opts.on("--group NAME", "Show only tasks in NAME without running them") do |name|
          raise Error.new("missing group name. Use --group NAME") if name.blank? || name.starts_with?('-')
          raise Error.new("pass one group with --group NAME") if @group
          @group = name
        end
        opts.on("--show", "Show candidate availability, checks, and commands") { mode(:show) }
        opts.on("--doctor", "Report tool and task availability") { mode(:doctor) }
        opts.on("--check-shell", "Parse shell lines without executing them (with --lint)") { @check_shell = true }
        opts.on("--lint", "Check every candidate independently of PATH") { mode(:lint) }
        opts.on("--completions", "Print shell completions") { mode(:completions) }
        opts.on("-h", "--help", "Show usage") { mode(:help) }
        opts.on("-v", "--version", "Print the version") { mode(:version) }
        opts.invalid_option do |flag|
          # Prefer a close Ruto spelling over recommending a real execution
          # for a mistyped preview flag. Short task flags are often unrelated.
          option = flag.partition('=').first
          if option == "--dry-run"
            raise Error.new("--dry-run takes no value. Use --dry-run to preview without executing")
          end
          # OptionParser already consumed valid --name=value options. Never
          # turn a malformed inspection request into an execution suggestion.
          if option != flag && Completions::OPTIONS.includes?(option)
            advice = case option
                     when "--why", "--tree", "--graph", "--show", "--doctor", "--web"
                       "Use #{option} TASK to inspect a task"
                     when "--completions"
                       "Use --completions SHELL to print a completion script"
                     else
                       "Run 'ruto --help' for usage"
                     end
            raise UsageError.new("#{option} takes no value", advice)
          end
          if (option.bytesize >= 4 && "--dry-run".starts_with?(option)) ||
             !Ruto.suggestion(option, {"--dry-run"}, tolerance: 2).empty?
            raise UsageError.new("unknown option '#{option}'", "Run 'ruto --help' for usage", "Did you mean '--dry-run'?")
          end
          forward = argument_hint(args, flag) unless @mode
          if forward && !flag.starts_with?("--")
            raise UsageError.new("unknown option '#{flag}'", forward[0], command: forward[1])
          end
          hint = Ruto.suggestion(option, Completions::OPTIONS, tolerance: forward ? 1 : nil)
          raise UsageError.new("unknown option '#{flag}'", forward[0], command: forward[1]) if hint.empty? && forward
          raise UsageError.new("unknown option '#{option}'", "Run 'ruto --help' for usage", hint)
        end
        opts.missing_option { |flag| raise UsageError.new("missing value for '#{flag}'", "Run 'ruto --help' for usage") }
      end
      if !separator && @mode.in?(:version, :help) && (flag = args.last?) && flag.in?("-h", "--help", "-v", "--version")
        if hint = argument_hint(args, flag)
          raise UsageError.new("'#{flag}' is a Ruto option", hint[0], command: hint[1])
        end
      end
      validate(!separator.nil?)
      parser
    end

    private def argument_hint(args : Array(String), flag : String) : Tuple(String, String?)?
      index = args.index(flag)
      return unless index && index > 0
      task = args[index - 1]
      return unless Parser.valid_name?(task) && @targets.includes?(task)
      # Truncating a longer invocation here could drop --dry-run, -f or
      # --using. Do not guess which later words belong to the task.
      if index < args.size - 1
        return {"Put Ruto options and task names before '--' and task arguments after it.", nil}
      end
      command = Process.quote(["ruto"] + args[0...index] + ["--", flag])
      {"To pass it to '#{task}', use", command}
    end

    private def validate(has_separator : Bool) : Nil
      if @dry_run && !@arguments.all?(&.valid_encoding?)
        raise Error.new("--dry-run requires UTF-8 task arguments")
      end
      if @group
        raise Error.new("--group only filters the task list. Use ruto --group NAME") if @mode && @mode != :list
        @mode = :list
      end
      raise Error.new("--format requires --graph") if @format && @mode != :graph
      raise Error.new("--all requires --tree or --graph") if @all && !@mode.in?(:tree, :graph)
      raise Error.new("--check-shell requires --lint") if @check_shell && @mode != :lint
      raise Error.new("--check requires --fmt") if @check && @mode != :fmt
      raise Error.new("choose either --tools or --without") if @simulate && @without
      if (@simulate || @without) && !@dry_run && !@mode.in?(:tree, :graph, :show, :doctor, :why)
        raise Error.new("simulation requires --dry-run, --why, --tree, --graph, --show, or --doctor")
      end
      raise Error.new("--jobs requires execution or --dry-run") if @jobs && @mode
      raise Error.new("--watch requires execution") if @watch && (@mode || @dry_run)
      raise Error.new("--profile requires execution") if @profile && (@mode || @dry_run)
      if @quiet || @verbose
        raise Error.new("choose either --quiet or --verbose") if @quiet && @verbose
        raise Error.new("--quiet and --verbose require execution") if @mode || @dry_run
      end
      if @mode
        if @using_tool && @mode.in?(:show, :doctor)
          raise Error.new("Use --dry-run --using TOOL TASK to preview a single route. Omit --using to inspect all candidates")
        end
        if @dry_run || has_separator || (@using_tool && (!@mode.in?(:tree, :graph, :why) || @all))
          raise UsageError.new("incompatible execution options", "Run 'ruto --help' for usage")
        end
        case @mode
        when :tree, :graph
          raise Error.new("Usage: ruto --#{@mode} [--all] TASK") unless @targets.size == 1
        when :doctor, :web
          raise Error.new("Usage: ruto --#{@mode} [TASK]") if @targets.size > 1
        when :show, :why
          raise Error.new("Usage: ruto --#{@mode} TASK") unless @targets.size == 1
        when :completions
          raise Error.new("Usage: ruto --completions SHELL") unless @targets.size == 1
        when :list, :groups, :help
          unless @targets.empty?
            command = "#{Ruto.invocation(@file)} --show #{Process.quote([@targets.first])}"
            action = @group ? "group" : @mode
            raise UsageError.new("--#{action} takes no task names", "To inspect a task, run", command: command)
          end
        else
          raise UsageError.new("unexpected arguments", "Run 'ruto --help' for usage") unless @targets.empty?
        end
      elsif @targets.empty?
        if @dry_run || @using_tool || @quiet || @verbose || @profile || @jobs || @watch || has_separator
          raise UsageError.new("expected at least one task", "Run 'ruto --help' for usage")
        end
        @mode = :list
      end
      raise Error.new("--json requires --list, --groups, --dry-run or --doctor") if @json && !@mode.in?(:list, :groups, :doctor) && !@dry_run
    end

    private def mode(value : Symbol) : Nil
      raise UsageError.new("choose one action", "Run 'ruto --help' for usage") if @mode
      @mode = value
    end

    private def watch(file : String, path : String, invocation_dir : String) : Int32
      executor = Executor.new(@error, @quiet, @verbose, invocation_dir: invocation_dir, profile: @profile, jobs: @jobs || 1)
      executor.with_signals do
        @error.puts @error_style.heading("Watching", "#{path} and inputs (Ctrl+C to stop)") unless @quiet
        loop do
          if signal = executor.cancelled
            return 128 + signal.value
          end
          watch_cycle(file, path, invocation_dir, executor).wait(executor)
        end
      end
    end

    private def watch_cycle(file, path, invocation_dir, executor) : Watcher
      # An editor may replace the file while we build the plan.
      initial = File.info?(file)
      tasks = load_tasks(file, path)
      plan = resolve(Resolver.new(tasks, file: @file), invocation_dir)
      watcher = Watcher.new(file, initial, plan)
      watcher.run(plan, executor)
      watcher
    rescue ex : Error
      # Start observing before reporting a missing input so even an
      # immediate fix will be noticed. Keep the plan on shell errors.
      watcher ||= Watcher.new(file, initial)
      report(ex)
      watcher
    end

    private def load_tasks(file, path) : Array(Task)
      raise Error.new("#{path} must be a regular file") unless File.file?(file)
      tasks = File.open(file) { |io| Parser.parse(io, path, include_docs: false) }
      raise Error.new(ProjectFile.empty_hint(path)) if tasks.empty?
      tasks
    rescue ex : IO::Error
      raise Error.new("cannot open #{path}: #{ex.message}")
    end

    private def resolve(resolver, invocation_dir) : ExecutionPlan
      plan = resolver.resolve(@targets, @using_tool, @arguments, explain: @dry_run || @verbose)
      if @verbose && Dir.current != invocation_dir
        @error.puts "#{@error_style.heading("Working directory:")} #{Dir.current}"
      end
      plan
    end

    private def dispatch(tasks : Array(Task), invocation_dir : String) : Int32
      if @mode == :lint
        problems = Linter.new(tasks).issues
        unless problems.empty?
          problems.each { |problem| diagnostic(problem) }
          return 2
        end
        if @check_shell
          executor = Executor.new
          tasks.each { |task| executor.check_syntax(task) }
        end
        @output.puts @style.heading("Lint", "No issues found.")
        return 0
      end

      if @mode == :web
        Simulator.new(tasks, @targets.first?, @file).serve(@output)
        return 0
      end

      unless @json || @mode == :graph
        if tools = @simulate
          simulation = "Simulated tools: #{tools.empty? ? "(none)" : tools.join(", ")}"
        elsif excluded = @without
          simulation = "Simulated PATH without: #{excluded.join(", ")}"
        end
      end
      resolver = Resolver.new(tasks, simulate: @simulate, without: @without, file: @file)
      case @mode
      when :why
        Inspector.new(resolver, @output, simulation).why(@targets.first, @using_tool)
      when :show
        return Inspector.new(resolver, @output, simulation).show(@targets.first)
      when :doctor
        inspector = Inspector.new(resolver, @output, simulation)
        return inspector.doctor_json(tasks, @targets.first?, @simulate, @without) if @json
        return inspector.show(@targets.first, advice: true) unless @targets.empty?
        return inspector.doctor(tasks)
      when :graph
        Graph.new(@targets.first, resolver, @all, @using_tool).write(@output, @format || "mermaid")
      when :tree
        @output.puts @style.muted(simulation) if simulation
        tree = Tree.new(@output)
        return tree.all(@targets.first, resolver) if @all
        tree.selected(@targets, resolver, @using_tool)
      else
        plan = resolve(resolver, invocation_dir)
        jobs = @jobs || 1
        unless @dry_run
          return Executor.run(plan, @error, @quiet, @verbose, invocation_dir: invocation_dir, profile: @profile, jobs: jobs)
        end
        if @json
          Inspector.plan_json(plan, @output, @targets, @simulate, @without, invocation: resolver.invocation, jobs: jobs)
        else
          directory = Dir.current if Dir.current != invocation_dir
          plan.preview(@output, simulation: simulation, directory: directory, invocation: resolver.invocation, jobs: jobs)
        end
      end
      0
    rescue ex : Error
      # Resolution can fail before the report prints its simulation context.
      @output.puts @style.muted(simulation) if simulation && @mode != :tree
      raise ex
    end
  end
end
