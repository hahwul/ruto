require "colorize"
require "./task"

module Ruto
  # Crystal's global color setting considers both streams together. A pipe
  # on stdout should leave diagnostics on an interactive stderr readable.
  struct Style
    @enabled : Bool

    def initialize(io : IO)
      @enabled = Colorize.default_enabled?(io)
    end

    def accent(text : String)
      text.colorize.cyan.bold.toggle(@enabled)
    end

    def task(task : Task) : String
      return task.description unless @enabled
      "#{accent(task.label)} (#{task.location})"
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
