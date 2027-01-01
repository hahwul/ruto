require "colorize"
require "./task"

module Ruto
  # Crystal's global color setting considers both streams together. A pipe
  # on stdout should leave diagnostics on an interactive stderr readable.
  struct Style
    PREFIX          = "ruto │ "
    LABEL_WIDTH     = 8
    SUBTITLE_INDENT = " " * PREFIX.size

    private COLUMN_LIMIT = 32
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

    # Ignore unusually long names when aligning listings and doctor reports.
    def self.column_width(names) : Int32
      names.max_of? { |name| name.size <= COLUMN_LIMIT ? name.size : 0 } || 0
    end

    def brand(text = "ruto")
      text.colorize(255, 121, 73).bold.toggle(@enabled)
    end

    def prefix : String
      @enabled ? "#{brand} #{muted("│")} " : PREFIX
    end

    def label(word : String, *, align = true)
      text = align ? word.ljust(LABEL_WIDTH) : word
      case word
      when "Skipped", "Rejected"                                             then warning(text)
      when "Selected", "Finished", "Created", "Formatted", "Checked", "Lint" then success(text)
      when "Failed", "Error"                                                 then error(text)
      when "Time", "Total"                                                   then muted(text)
      else                                                                        accent(text)
      end
    end

    def heading(word : String, detail = nil) : String
      detail ? "#{prefix}#{label(word)}  #{detail}" : "#{prefix}#{label(word, align: false)}"
    end

    def report(io : IO, title : String, detail = nil, *, description = nil, simulation = nil, directory = nil) : Nil
      io.puts heading(title, detail)
      io.puts "#{SUBTITLE_INDENT}#{description}" if description
      io.puts "#{SUBTITLE_INDENT}#{muted(simulation)}" if simulation
      io.puts "#{SUBTITLE_INDENT}#{muted("Working directory: #{directory}")}" if directory
      io.puts
    end

    def condition(text : String)
      text.colorize.cyan.toggle(@enabled)
    end

    def task_name(name : String)
      name.colorize.bold.toggle(@enabled)
    end

    def route(task : Task) : String
      return task.label unless @enabled
      name = task_name(task.name)
      return name.to_s unless condition = task.condition
      route = self.condition("[#{condition}]")
      "#{name} #{route}"
    end

    def self.duration(ms : Float64) : String
      ms >= 1000 ? "%.2f s" % (ms / 1000) : "%.2f ms" % ms
    end

    def group(text : String, index : Int32)
      text.colorize(GROUP_COLORS[index % GROUP_COLORS.size]).bold.toggle(@enabled)
    end

    def task(task : Task) : String
      return task.description unless @enabled
      "#{route(task)} #{muted("(#{task.location})")}"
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
