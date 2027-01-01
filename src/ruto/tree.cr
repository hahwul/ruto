require "./resolver"

module Ruto
  # Traverse an explicit stack so a long task chain never consumes the
  # process stack. Expand a shared task once, including in the full tree.
  class Tree
    private record Node, name : String, depth : Int32, last : Bool,
      route : Resolver::Route? = nil

    def initialize(@output : IO)
      @style = Style.new(@output)
      @seen = Set(String).new
      @branches = [] of Bool
      @pending = [] of Node
    end

    def selected(names : Array(String), resolver : Resolver, using_tool : String?) : Nil
      resolver.with_selections(names, using_tool) do |roots, selected|
        walk(roots) do |node|
          task = selected[node.name]
          if print_name(node.name, @style.route(task))
            children(task, node.depth)
          end
        end
      end
    end

    def all(name : String, resolver : Resolver) : Int32
      routes = resolver.all_routes(name)
      walk([resolver.canonical(name)]) do |node|
        if route = node.route
          task = route.task
          label = @style.condition("[#{task.condition || "unconditional"}]")
          status = if route.blockers.empty?
                     "#{@style.success("✓")} #{label}#{route.selected ? " (selected)" : ""}"
                   else
                     "#{@style.warning("✗")} #{label} - #{route.blockers.join(", ")}"
                   end
          @output.puts "#{status} #{@style.muted("(#{task.location})")}"
          children(task, node.depth)
        elsif print_name(node.name, @style.task_name(node.name).to_s)
          routes[node.name].reverse_each.with_index do |candidate, i|
            @pending << Node.new(node.name, node.depth + 1, i.zero?, candidate)
          end
        end
      end
      0
    end

    private def print_name(name : String, label : String) : Bool
      fresh = @seen.add?(name)
      @output.puts "#{label}#{fresh ? "" : @style.muted(" (shared)")}"
      fresh
    end

    private def children(task : Task, depth : Int32) : Nil
      task.dependencies.reverse_each.with_index do |dep, index|
        @pending << Node.new(dep, depth + 1, index.zero?)
      end
    end

    private def walk(roots : Array(String), & : Node ->) : Nil
      roots.reverse_each { |root| @pending << Node.new(root, 0, true) }
      while node = @pending.pop?
        depth = node.depth
        if depth > 0
          # Bound line length even for generated projects with huge depth.
          @output.print "[depth #{depth}] " if depth > 32
          (Math.max(0, depth - 32)...(depth - 1)).each do |i|
            @output.print @branches[i] ? "    " : "│   "
          end
          @output.print node.last ? "└── " : "├── "
        end
        while @branches.size >= depth && !@branches.empty?
          @branches.pop
        end
        @branches << node.last if depth > 0
        yield node
      end
    end
  end
end
