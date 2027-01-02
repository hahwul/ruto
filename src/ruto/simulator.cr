require "http/server"
require "json"
require "random/secure"
require "./graph"

module Ruto
  # Keep the parsed project and initial PATH inventory for the lifetime of
  # the preview. Each request gets fresh selection and project file caches.
  class Simulator
    @target : String
    @targets : Array(String)
    @tools : Set(String)
    @detected : Set(String)

    def initialize(@tasks : Array(Task), target : String?, @file : String?)
      resolver = Resolver.new(@tasks, file: @file)
      @targets = @tasks.map(&.name).uniq!
      @target = target ? resolver.canonical(target) : @targets.first
      unless @targets.includes?(@target)
        raise UsageError.new("undefined task '#{@target}'", "To list available tasks, run",
          Ruto.suggestion(@target, @targets), resolver.invocation)
      end
      @tools = @tasks.flat_map(&.tools).to_set
      @detected = @tools.select { |tool| resolver.executable(tool) }.to_set
    end

    def serve(output : IO) : Nil
      path = "/#{Random::Secure.hex(16)}/"
      host = ""
      server = HTTP::Server.new do |context|
        request, response = context.request, context.response
        response.headers["Cache-Control"] = "no-store"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Content-Security-Policy"] = "default-src 'none'; img-src data:; style-src 'self'; script-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
        unless request.method == "GET" && request.headers["Host"]? == host
          response.respond_with_status(403)
          next
        end
        case request.path
        when path
          response.content_type = "text/html; charset=utf-8"
          response << {{ read_file("#{__DIR__}/web/index.html") }}
        when path + "style.css"
          response.content_type = "text/css"
          response << {{ read_file("#{__DIR__}/web/style.css") }}
        when path + "app.js"
          response.content_type = "text/javascript"
          response << {{ read_file("#{__DIR__}/web/app.js") }}
        when path + "plan"
          response.content_type = "application/json"
          preview(request.query_params, response)
        else
          response.respond_with_status(404)
        end
      end
      # A preview can include every tool. Allow for &tool= and percent
      # encoding of names such as c++ even in large inventories.
      query_size = @targets.max_of(&.bytesize) * 3 + @tools.sum { |name| 6 + name.bytesize * 3 }
      server.max_request_line_size = Math.max(HTTP::MAX_REQUEST_LINE_SIZE, query_size + 128)
      host = server.bind_unused_port("127.0.0.1").to_s
      output.puts "Route simulator: http://#{host}#{path}"
      output.puts "Read-only preview. Press Ctrl+C to stop."
      output.flush
      server.listen
    end

    private def preview(params, response) : Nil
      target = params["target"]? || @target
      tools = params.has_key?("target") ? params.fetch_all("tool").to_set : @detected
      unless (params.empty? || params.has_key?("target")) && @targets.includes?(target) && tools.subset_of?(@tools)
        response.respond_with_status(400)
        return
      end

      resolver = Resolver.new(@tasks, simulate: tools, file: @file)
      command = "#{resolver.invocation(inspection: true)} --tree --all #{target}"
      project = {targets: @targets, target: target, tools: @tools, detected: @detected,
                 os: Resolver::HOST_OS, command: command}
      begin
        routes = resolver.all_routes(target)
      rescue ex : Error
        # Invalid branches follow --tree --all diagnostics. Keep the selector
        # available so an unrelated target can still be inspected.
        project.merge({error: ex.message}).to_json(response)
        return
      end

      selected = {} of String => Task
      graph = routes.transform_values do |candidates|
        candidates.map_with_index do |route, index|
          task = route.task
          selected[task.name] = task if route.selected
          {
            id: Graph.candidate_id(task, index + 1), status: Graph.status(route),
            label: task.label, location: task.location,
            blockers: route.blockers, dependencies: task.dependencies, edges: task.dependency_labels,
            tools: task.tools, os: task.os, files: task.files, check: task.check ? "unknown" : nil,
          }
        end
      end
      steps = [] of String
      if selected.has_key?(target)
        ExecutionPlan.each_task([target], selected) { |task| steps << task.label }
      end
      project.merge({graph: graph, steps: steps}).to_json(response)
    end
  end
end
