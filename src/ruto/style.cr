require "colorize"
require "./task"

module Ruto
  # Crystal's global color setting considers both streams together. A pipe
  # on stdout should leave diagnostics on an interactive stderr readable.
  struct Style
    private GROUP_COLORS = {:magenta, :yellow, :green, :light_blue}

    @enabled : Bool

    def initialize(io : IO)
      @enabled = Colorize.default_enabled?(io)
    end

    def accent(text : String)
      text.colorize.cyan.bold.toggle(@enabled)
    end

    def muted(text : String)
      text.colorize.dim.toggle(@enabled)
    end

    def route(task : Task) : String
      return task.name unless condition = task.condition
      route = "[#{condition}]".colorize.cyan.toggle(@enabled)
      "#{task.name} #{route}"
    end

    def self.duration(ms : Float64) : String
      ms >= 1000 ? "%.2f s" % (ms / 1000) : "%.2f ms" % ms
    end

    def group(text : String, index : Int32)
      text.colorize(GROUP_COLORS[index % GROUP_COLORS.size]).bold.toggle(@enabled)
    end

    def task(task : Task) : String
      return task.description unless @enabled
      "#{accent(task.label)} (#{task.location})"
    end

    def command_prefix : String
      "   #{accent("$")} "
    end

    def success(text : String)
      text.colorize.green.toggle(@enabled)
    end

    def warning(text : String)
      text.colorize.yellow.toggle(@enabled)
    end

    def error(text : String)
      text.colorize.red.bold.toggle(@enabled)
    end
  end
end
