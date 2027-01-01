require "./resolver"

module Ruto
  # Keep one cursor per depth, even when a task has thousands of children.
  class Tree
    private alias Siblings = Array(String) | Array(Resolver::Route)
    private record Level, entries : Siblings, index : Int32 = 0 do
      def exhausted? : Bool
        index == entries.size
      end
    end

    def initialize(@output : IO)
      @style = Style.new(@output)
      @seen = Set(String).new
    end

    def selected(names : Array(String), resolver : Resolver, using_tool : String?) : Nil
      resolver.with_selections(names, using_tool) do |roots, selected|
        walk(roots) do |name|
          task = selected[name]
          task.dependencies if print_name(name, @style.route(task))
        end
      end
    end

    def all(name : String, resolver : Resolver) : Int32
      routes = resolver.all_routes(name)
      walk([resolver.canonical(name)]) do |key, route|
        if route
          task = route.task
          label = @style.condition("[#{task.condition || "unconditional"}]")
          status = if route.blockers.empty?
                     "#{@style.success("✓")} #{label}#{route.selected ? " (selected)" : ""}"
                   else
                     "#{@style.warning("✗")} #{label} - #{route.blockers.join(", ")}"
                   end
          @output.puts "#{status} #{@style.muted("(#{task.location})")}"
          task.dependencies
        elsif print_name(key, @style.task_name(key).to_s)
          routes[key]
        end
      end
      0
    end

    private def print_name(name : String, label : String) : Bool
      fresh = @seen.add?(name)
      @output << label
      @output << @style.muted(" (shared)") unless fresh
      @output.puts
      fresh
    end

    private def walk(roots : Array(String), & : String, Resolver::Route? -> Siblings?) : Nil
      @seen.clear
      levels = [Level.new(roots)]
      while level = levels.last?
        if level.exhausted?
          levels.pop
          next
        end
        depth = levels.size - 1
        item = level.entries[level.index]
        # Advance before descending. Exhausted ancestors have no more
        # siblings to connect with a vertical branch.
        levels[depth] = level.copy_with(index: level.index + 1)
        if depth > 0
          @output.print "[depth #{depth}] " if depth > 32
          (Math.max(1, depth - 31)...depth).each do |i|
            @output.print levels[i].exhausted? ? "    " : "│   "
          end
          @output.print levels[depth].exhausted? ? "└── " : "├── "
        end
        children = item.is_a?(String) ? yield(item, nil) : yield(item.task.name, item)
        levels << Level.new(children) if children && !children.empty?
      end
    end
  end
end
