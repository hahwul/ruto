require "html"

module Ruto
  class Graph
    private HEIGHT = 76
    private GAP    = 64
    private record Box, x : Int32, y : Int32, width : Int32 do
      def center : Int32
        x + width // 2
      end
    end

    # Both resolver traversals put parents before dependencies. Move a
    # shared prerequisite below its deepest parent without revisiting paths.
    private def layout
      ranks = Hash(String, Int32).new(0)
      rows = [] of Array(Node)
      @groups.each do |name, nodes|
        rank = ranks[name]
        rows << [] of Node if rank == rows.size
        rows[rank].concat(nodes)
        nodes.each do |node|
          node.dependencies.each { |dep| ranks[dep] = Math.max(ranks[dep], rank + 1) }
        end
      end

      boxes = {} of String => Box
      widths = rows.map do |row|
        row.sum { |node| box_width(node) + 24 }
      end
      width = widths.max + 48
      rows.each_with_index do |row, rank|
        x = (width - widths[rank]) // 2 + 12
        row.each do |node|
          box = Box.new(x, 16 + rank * (HEIGHT + GAP), box_width(node))
          boxes[node.id] = box
          x += box.width + 24
        end
      end
      {boxes, width, rows.size * (HEIGHT + GAP) - GAP + 32}
    end

    private def box_width(node) : Int32
      Math.max(180, 36 + Math.max(node.label.size * 10, node.summary.size * 8))
    end

    private def html(io) : Nil
      boxes, width, height = layout
      title = HTML.escape(@root)
      io.puts <<-HTML
        <!doctype html>
        <html lang="en">
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>#{title} · Ruto dependency graph</title>
        <style>
          body { margin: 2rem; font: 1rem system-ui, sans-serif; color: #172033; background: #f8fafc }
          h1 { font-size: 1.5rem; overflow-wrap: anywhere }
          p { color: #475569 }
          main { overflow: auto; background: white; border: 1px solid #dbe3ee; border-radius: 12px; padding: 1rem 0 }
          svg { display: block; margin: auto; font: 13px monospace; text-anchor: middle }
          .label { font-size: 15px; font-weight: bold }
          .edge:hover { stroke: #0f172a; stroke-width: 3 }
          .edge { stroke: #64748b; stroke-width: 1.5; fill: none; marker-end: url(#arrow) }
        </style>
        <body>
        <h1>#{title} · #{@all ? "All candidates" : "Selected plan"}</h1>
        <p>Arrows point to prerequisites. Numbers follow declaration order within each task.</p>
        <main>
        <svg width="#{width}" height="#{height}" role="img" aria-label="Dependency graph for #{title}">
        <defs><marker id="arrow" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto"><path d="M0 0 L8 4 L0 8 Z" fill="#64748b"/></marker></defs>
        HTML
      each_edge do |parent, child|
        from, to = boxes[parent.id], boxes[child.id]
        y = from.y + HEIGHT
        mid = y + GAP // 2
        # Long edges bypass intervening rows in the outside margin.
        path = if to.y == y + GAP
                 "C#{from.center} #{mid} #{to.center} #{mid} #{to.center} #{to.y}"
               else
                 side = from.center < width // 2 ? 12 : width - 12
                 "V#{mid} H#{side} V#{to.y - GAP // 2} H#{to.center} V#{to.y}"
               end
        io.puts %(<path class="edge" d="M#{from.center} #{y} #{path}"/>)
      end
      each_node do |node|
        box = boxes[node.id]
        color, fill = COLORS[node.status]
        io.puts %(<g id="#{node.id}" class="#{node.status}" fill="#{color}">)
        io.puts %(<rect x="#{box.x}" y="#{box.y}" width="#{box.width}" height="#{HEIGHT}" rx="9" fill="#{fill}" stroke="#{color}"/>)
        io.puts %(<text class="label" x="#{box.center}" y="#{box.y + 31}">#{HTML.escape(node.label)}</text>)
        io.puts %(<text x="#{box.center}" y="#{box.y + 54}">#{HTML.escape(node.summary)}</text></g>)
      end
      io.puts "</svg></main></body></html>"
    end
  end
end
