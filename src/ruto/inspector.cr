require "json"
require "./resolver"
require "./task_list"

module Ruto
  class Inspector
    def self.list_json(list : TaskList, output : IO, group : String? = nil, *, invocation = "ruto") : Nil
      JSON.build(output) do |json|
        json.array do
          list.candidates.each do |name, variants|
            next if group && !list.member?(name, group)
            json.object do
              json.field "name", name
              json.field "description", list.descriptions[name]
              json.field("groups") { json.array { list.each_group(name) { |group| json.string(group) } } }
              json.field("aliases") { json.array { list.each_alias(name) { |other| json.string(other) } } }
              json.field "candidates" do
                json.array do
                  variants.each do |task|
                    json.object { task_fields(json, task, invocation) }
                  end
                end
              end
            end
          end
        end
      end
      output.puts
    end

    def self.plan_json(plan : ExecutionPlan, output : IO, targets, tools, without, *, invocation = "ruto", jobs = 1) : Nil
      plan.steps.each { |step| validate_tool_path(step.executable) }
      JSON.build(output) do |json|
        json.object do
          json.field "targets", targets
          json.field "jobs", jobs if jobs > 1
          json.field "tools", tools
          json.field "without", without
          json.field "steps" do
            json.array do
              plan.steps.each do |step|
                json.object do
                  json.field "name", step.task.name
                  task_fields(json, step.task, invocation, step.forced)
                  json.field "check_status", step.task.check ? "unknown" : nil
                  json.field "arguments", step.arguments || Tuple.new
                  json.field "forced_by", step.forced
                  json.field("reason") { json.string { |io| step.write_reason(io) } }
                  json.field "rejected", step.rejected
                end
              end
            end
          end
        end
      end
      output.puts
    end

    protected def self.validate_tool_path(path : String?) : Nil
      if path && !path.valid_encoding?
        raise Error.new("--json requires UTF-8 executable paths. Check PATH")
      end
    end

    protected def self.route_fields(json : JSON::Builder, task : Task, invocation : String, forced : String? = nil) : Nil
      json.field "location", task.location
      json.field "description", task.doc
      json.field "conditions", task.conditions
      json.field "dependencies", task.dependencies
      if spec = task.argument_spec
        json.field "argument_spec" do
          json.object do
            json.field "min", spec.minimum
            json.field "max", spec.maximum
            json.field "constraints", spec.constraints
            json.field "usage", spec.usage(task.name, invocation, forced)
          end
        end
      end
      if arguments = task.dependency_arguments
        forwarded = arguments.compact_map { |i, parts| task.dependencies[i] if parts.includes?("$@") }
        json.field "forwarded_dependencies", forwarded unless forwarded.empty?
        if arguments.any? { |_, parts| parts.size > 1 || parts.first != "$@" }
          json.field "dependency_arguments", Array.new(task.dependencies.size) { |i| arguments[i]? }
        end
      end
    end

    private def self.task_fields(json : JSON::Builder, task : Task, invocation : String, forced : String? = nil) : Nil
      route_fields(json, task, invocation, forced)
      json.field "check", task.check.try(&.text)
      json.field "commands" do
        json.array { task.each_command { |command| json.string(command.text) } }
      end
    end

    def initialize(@resolver : Resolver, @output : IO, @simulation : String? = nil)
      @style = Style.new(@output)
    end

    def why(name : String, using_tool : String?) : Nil
      plan = @resolver.resolve(name, using_tool, explain: false, validate_arguments: false)
      # The single root follows its dependencies in execution order.
      root = plan.steps.last
      choice = @style.route(root.task)
      if number = @resolver.candidate_number_if_ambiguous(root.task)
        choice += " #{@style.accent("##{number}")}"
        description = root.task.doc || root.task.location
      end
      @style.report(@output, "Selected", choice, description: description, simulation: @simulation)
      reported = Set(String).new
      explain(root, reported)
      return if plan.steps.size == 1

      @output.puts "\n#{@style.accent("Prerequisites")}"
      plan.steps.each do |step|
        explain(step, reported, implementation_label(step.task)) unless step.task == root.task
      end
    end

    private def implementation_label(task : Task) : String?
      return unless number = @resolver.candidate_number_if_ambiguous(task)
      label = @style.accent("##{number}")
      task.doc ? "#{label} · #{task.doc}" : label.to_s
    end

    private def explain(step : Selection, reported : Set(String), detail : String? = nil) : Nil
      rejected = false
      @resolver.each_rejection(step.task.name, reported) do |task, causes, depth|
        @output.puts if rejected && depth.zero?
        rejected = true
        indent = "  " * Math.min(depth + 1, 12)
        mark = depth.zero? ? "✗" : "↳"
        @output.puts "#{indent}#{@style.warning(mark)} #{@style.task(task)}"
        @output.puts "#{indent}  #{causes.join(", ")}"
      end
      @output.puts if rejected
      @output << "  " << @style.success("✓") << ' ' << @style.task(step.task)
      @output << ' ' << detail if detail
      @output << "\n    "
      step.write_reason(@output, "\n    ")
      @output.puts
      later = @resolver.untried_count(step.task)
      if later > 0
        noun = later == 1 ? "candidate" : "candidates"
        @output.puts "    #{@style.muted("Skipped #{later} later #{noun} after the first complete match.")}"
      end
    end

    def show(name : String, advice = false) : Int32
      name = @resolver.canonical(name)
      command_prefix = @style.command_prefix
      invalid = false
      index = 0
      alternatives = [] of String
      matched = Set(String).new
      @resolver.each_candidate(name) do |route|
        task = route.task
        invalid ||= route.invalid
        if index.zero?
          @style.report(@output, advice ? "Doctor" : "Routes", @style.task_name(name), simulation: @simulation)
        else
          @output.puts
        end
        index += 1
        @output.puts "#{index}. #{@style.task(task)}"
        @output.puts "   #{task.doc}" if task.doc
        task.argument_spec.try { |spec| @output.puts "   #{spec.usage(task.name, @resolver.invocation)}" }
        @output.puts "   Requires: #{task.dependency_labels.join(", ")}" unless task.dependencies.empty?
        status = if route.invalid
                   @style.error("invalid")
                 elsif !route.blockers.empty?
                   @style.warning("unavailable")
                 elsif route.selected
                   @style.success("available (selected)")
                 else
                   @style.success("available")
                 end
        @output.puts "   Status: #{status}"
        route.blockers.each { |blocker| @output.puts "   Reason: #{blocker}" }
        if advice
          if route.blockers.empty?
            # A tool already required by a viable earlier candidate would
            # pin that candidate instead of the one we are recommending.
            if tool = task.tools.find { |name| !matched.includes?(name) }
              alternatives << tool
            end
            matched.concat(task.tools)
          end
          next
        end
        if check = task.check
          @output.puts "   #{@style.warning("?")} #{check.text} (unknown)"
        end
        task.each_command { |command| @output << command_prefix << command.text << '\n' }
      end
      if advice
        tips = [] of String
        if hint = @resolver.file_hint
          tips << hint
        end
        unless @resolver.simulated?
          @resolver.missing_tools.each do |tool|
            tips << "Install '#{tool}' or add it to PATH to enable routes that require it."
          end
          command = @resolver.invocation
          alternatives.each { |tool| tips << "Available route: #{command} --using #{tool} #{name}" } unless invalid
        end
        unless tips.empty?
          @output.puts "\n#{@style.accent("Advice")}"
          tips.each { |tip| @output.puts "  #{tip}" }
        end
      end
      invalid ? 2 : 0
    end

    def doctor(tasks : Array(Task)) : Int32
      invalid = false
      blocked = false
      statuses = @resolver.each_status
      tools = declared_tools(tasks)
      @style.report(@output, "Doctor", simulation: @simulation)
      @output.puts @style.accent("Tools") unless tools.empty?
      tool_width = Style.column_width(tools)
      tools.each do |tool|
        path = @resolver.executable(tool)
        status = if !path
                   @style.warning(@resolver.excluded?(tool) ? "excluded by --without" : "missing")
                 elsif @resolver.simulated?
                   @style.success("available")
                 else
                   "#{@style.success("available")} #{@style.muted("(#{path})")}"
                 end
        @output.puts "  #{@style.task_name(tool.ljust(tool_width))}  #{status}"
      end
      @output.puts unless tools.empty?
      @output.puts @style.accent("Tasks")
      available = "  #{@style.success("available")}"
      unavailable = "  #{@style.warning("unavailable")} - "
      invalid_label = "  #{@style.error("invalid")} - "
      task_width = Style.column_width(tasks.each.map(&.name))
      statuses.each do |(name, task, error, reason)|
        @output << "  " << @style.task_name(name.ljust(task_width))
        if error
          invalid = true
          @output << invalid_label << error
        elsif task
          @output << available
          if condition = task.condition
            @output << " via " << @style.condition(condition)
          end
        else
          blocked = true
          @output << unavailable << reason
        end
        @output.puts
      end
      @output.puts "\nTo inspect unavailable candidates, run\n  #{@resolver.invocation(inspection: true)} --show TASK" if blocked
      invalid ? 2 : 0
    end

    private def declared_tools(tasks : Array(Task)) : Set(String)
      tools = Set(String).new
      tasks.each { |task| task.each_tool { |tool| tools << tool } }
      tools
    end

    def doctor_json(tasks : Array(Task), target : String?, simulate, without) : Int32
      # Validate the requested name before writing any JSON. Only a focused
      # diagnosis inspects candidates after the winner, as in the text report.
      routes = [] of Resolver::Route
      if target
        @resolver.each_candidate(target) { |route| routes << route }
        names = @resolver.inspected_tools.to_a
      else
        statuses = @resolver.each_status
        names = declared_tools(tasks)
      end
      # Report path errors before emitting the first byte of JSON.
      names.each { |name| self.class.validate_tool_path(@resolver.executable(name)) }
      invalid = false
      JSON.build(@output) do |json|
        json.object do
          json.field "target", target
          json.field "simulated", @resolver.simulated?
          json.field "simulation" do
            json.object do
              json.field "tools", simulate
              json.field "without", without
            end
          end
          json.field "tasks" do
            json.array do
              if statuses
                statuses.each do |(name, task, error, reason)|
                  invalid ||= !error.nil?
                  diagnostic(json, name, task, !error.nil?, error || reason)
                end
              else
                winner = routes.find(&.selected).try(&.task)
                problem = routes.find(&.invalid)
                invalid = !problem.nil?
                reason = (problem || routes.first).blockers.first? if invalid || !winner
                diagnostic(json, routes.first.task.name, winner, invalid, reason, routes)
              end
            end
          end
          json.field "tools" do
            json.array do
              names.each do |name|
                path = @resolver.executable(name)
                json.object do
                  json.field "name", name
                  json.field "available", !path.nil?
                  json.field "path", simulate ? nil : path
                  json.field "excluded", @resolver.excluded?(name)
                end
              end
            end
          end
        end
      end
      @output.puts
      invalid ? 2 : 0
    end

    private def diagnostic(json, name, winner, invalid, reason, routes = nil) : Nil
      json.object do
        json.field "name", name
        json.field "status", invalid ? "invalid" : winner ? "available" : "unavailable"
        json.field "reason", reason
        json.field "selected" do
          if winner
            json.object { self.class.route_fields(json, winner, @resolver.invocation) }
          else
            json.null
          end
        end
        if routes
          json.field "candidates" do
            json.array do
              routes.each do |route|
                json.object do
                  self.class.route_fields(json, route.task, @resolver.invocation)
                  json.field "status", route.status
                  json.field "selected", route.selected
                  json.field "blockers", route.blockers
                end
              end
            end
          end
        end
      end
    end
  end
end
