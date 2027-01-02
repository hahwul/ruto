require "./resolver"
require "./graph_html"

module Ruto
  class Graph
    FORMATS = %w[mermaid dot html]

    private COLORS = {
      "selected"  => {"#065f46", "#ecfdf5"},
      "available" => {"#1e40af", "#eff6ff"},
      "blocked"   => {"#9f1239", "#fff1f2"},
    }

    # Keep only shareable fields. The name and declaration number identify
    # the same node across formats, tool simulations and selection modes.
    private record Node, id : String, label : String, status : String, summary : String,
      dependencies : Array(String)

    @groups = {} of String => Array(Node)

    def initialize(name : String, resolver : Resolver, @all : Bool, using_tool : String?)
      @root = resolver.canonical(name)
      if @all
        resolver.all_routes(name).each do |key, routes|
          @groups[key] = routes.map_with_index do |route, index|
            node(route.task, index + 1, route.selected, route.blockers)
          end
        end
      else
        plan = resolver.resolve(name, using_tool, explain: false, validate_arguments: false)
        plan.steps.reverse_each do |step|
          task = step.task
          @groups[task.name] = [node(task, resolver.candidate_number(task))]
        end
      end
    end

    private def node(task, number, selected = true, blockers = nil) : Node
      # Prefix diagram keywords and encode punctuation, including the escape
      # character itself, so names such as a.b and a_b cannot collide.
      name = task.name.gsub(/[^a-zA-Z0-9]/) { |char| "_#{char[0].ord}_" }
      status = selected ? "selected" : "available"
      if blockers && !blockers.empty?
        status = "blocked"
        summary = "blocked: #{blockers.join(", ")}"
      end
      Node.new("n#{number}_#{name}", "#{task.label} ##{number}", status, summary || status, task.dependencies)
    end

    private def each_node(& : Node ->) : Nil
      @groups.each_value { |nodes| nodes.each { |node| yield node } }
    end

    private def each_edge(& : Node, Node ->) : Nil
      each_node do |parent|
        parent.dependencies.each do |name|
          @groups[name].each { |child| yield parent, child }
        end
      end
    end

    def write(io : IO, format : String) : Nil
      case format
      when "mermaid" then mermaid(io)
      when "dot"     then dot(io)
      when "html"    then html(io)
      else                raise Error.new("unknown graph format '#{format}'")
      end
    end

    private def mermaid(io) : Nil
      io.puts "flowchart TD"
      each_node do |node|
        label = "#{node.label} (#{node.summary})".gsub(/["&<>\x60]/) { |char| "##{char[0].ord};" }
        io.puts %(  #{node.id}["#{label}"]:::#{node.status})
      end
      each_edge { |parent, child| io.puts "  #{parent.id} --> #{child.id}" }
      COLORS.each do |status, (color, fill)|
        io.puts "  classDef #{status} fill:#{fill},stroke:#{color},color:#{color}"
      end
    end

    private def dot(io) : Nil
      io.puts "digraph ruto {"
      io.puts "  node [shape=box, style=\"rounded,filled\"];"
      each_node do |node|
        color, fill = COLORS[node.status]
        label = "#{node.label}\n#{node.summary}".gsub({'\\' => "\\\\", '"' => "\\\"", '\n' => "\\n"})
        io.puts %(  #{node.id} [label="#{label}", color="#{color}", fillcolor="#{fill}", fontcolor="#{color}"];)
      end
      each_edge { |parent, child| io.puts "  #{parent.id} -> #{child.id};" }
      io.puts "}"
    end
  end
end
