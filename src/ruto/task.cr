require "levenshtein"
require "./argument_spec"

module Ruto
  class Error < Exception
  end

  # Keep the compact message for JSON diagnostics and library callers.
  # The CLI can lay out the parts without parsing user input or shell quoting.
  class UsageError < Error
    getter problem : String
    getter advice : String
    getter suggestion : String
    getter command : String?

    def initialize(@problem, @advice, suggestion = "", @command = nil)
      @suggestion = suggestion.strip
      hint = @suggestion.empty? ? "" : " #{@suggestion}"
      suffix = @command ? "\n  #{@command}" : ""
      super("#{@problem}.#{hint} #{@advice}#{suffix}")
    end
  end

  def self.invocation(file : String?) : String
    file ? Process.quote(["ruto", "-f", file]) : "ruto"
  end

  def self.suggestion(name : String, choices : Enumerable(String), *, tolerance = nil) : String
    return "" unless (2..128).includes?(name.bytesize)
    tolerance ||= name.bytesize < 5 ? 1 : 2
    match = Levenshtein.find(name, tolerance) do |finder|
      choices.each do |choice|
        finder.test(choice) if (choice.bytesize - name.bytesize).abs <= tolerance
      end
    end
    match ? " Did you mean '#{match}'?" : ""
  end

  # Bulk diagnostics must not scan all names for every broken reference.
  # Bound optional spelling comparisons while still reporting every error.
  def self.dependency_hint(name : String, tasks : Hash(String, Array(Task)),
                           aliases : Hash(String, String), hints : Hash(String, String)) : String
    hints.fetch(name) do
      return "" if hints.size.to_i64 * (tasks.size + aliases.size) >= 250_000
      hints[name] = suggestion(name, tasks.each_key.chain(aliases.each_key))
    end
  end

  # Lint and full-tree inspection follow every declaration, independent of
  # this host. Return defined names in dependency-first order. Callers report
  # undefined edges at their referring headers when checking each task.
  def self.dependency_order(groups : Hash(String, Array(Task)), roots, & : Task, String ->) : Array(String)
    order = [] of String
    # Each visited name has its active stack position, or -1 once done.
    positions = {} of String => Int32
    stack = [] of Tuple(String, Int32, Int32)
    roots.each do |root|
      next if positions.has_key?(root)
      positions[root] = 0
      stack << {root, 0, 0}
      while frame = stack.pop?
        name, candidate, index = frame
        if task = groups[name][candidate]?
          if dep = task.dependencies[index]?
            stack << {name, candidate, index + 1}
            if start = positions[dep]?
              next if start < 0
              # Only the suffix from the repeated task is part of the cycle.
              # Copying the whole ancestry for every short cycle is quadratic.
              path = String.build do |io|
                (start...stack.size).each { |i| io << stack[i].first << " -> " }
                io << dep
              end
              yield task, path
            elsif groups.has_key?(dep)
              positions[dep] = stack.size
              stack << {dep, 0, 0}
            end
          else
            stack << {name, candidate + 1, 0}
          end
        else
          positions[name] = -1
          order << name
        end
      end
    end
    order
  end

  struct Command
    getter text : String

    # Share the source filename across body lines until a command fails.
    def initialize(@text, @location : String, @line : Int32? = nil)
    end

    def location : String
      @line.try { |number| "#{@location}:#{number}" } || @location
    end

    def copy_with(text = @text, location = self.location) : Command
      Command.new(text, location)
    end

    def_clone
    def_equals_and_hash text, location
  end

  # Each declaration is a separate candidate, including repeated names.
  class Task
    getter name : String
    getter conditions : Array(String)
    getter tools : Array(String) do
      result = [] of String
      each_tool { |tool| result << tool }
      result
    end
    getter os : String?
    getter files : Array(String) do
      result = [] of String
      each_file { |file| result << file }
      result
    end
    getter dependencies : Array(String)
    # Indices survive alias resolution and distinguish repeated edges.
    getter dependency_arguments : Hash(Int32, Array(String))?

    getter doc : String?
    getter groups : Array(String)?
    getter aliases : Array(String)?
    property argument_spec : ArgumentSpec?
    property watch_patterns : Array(String)?
    property check : Command?
    getter commands : Array(Command) { Array(Command).new(1) }

    def initialize(@name, @conditions, @dependencies, @location : String, @doc = nil, @groups = nil, @aliases = nil, *, @line : Int32? = nil, @dependency_arguments = nil)
      @os = @conditions.find(&.starts_with?("os:")).try &.lchop("os:")
    end

    # Most CLI modes never need to render a header location.
    def location : String
      @line.try { |number| "#{@location}:#{number}" } || @location
    end

    def self.by_name(tasks : Array(Task), aliases : Hash(String, String)? = nil) : Hash(String, Array(Task))
      # Most names have a single declaration. Grow only for alternatives.
      groups = {} of String => Array(Task)
      tasks.each do |task|
        groups.put_if_absent(task.name) { Array(Task).new(1) } << task
        task.aliases.try &.each { |other| aliases[other] = task.name } if aliases
      end
      groups
    end

    # Inspection and availability checks can stop at the first mismatch
    # without materializing separate arrays for tools and files.
    def each_tool(& : String ->) : Nil
      @conditions.each { |value| yield value unless value.includes?(':') }
    end

    def each_file(& : String ->) : Nil
      @conditions.each { |value| yield value.lchop("file:") if value.starts_with?("file:") }
    end

    # A task can consist entirely of prerequisites. Reading its body should
    # leave the lazily allocated command array untouched in that case.
    def each_command(& : Command ->) : Nil
      @commands.try &.each { |command| yield command }
    end

    def dependency_labels : Array(String)
      return dependencies unless arguments = dependency_arguments
      dependencies.map_with_index do |name, i|
        (parts = arguments[i]?) ? "#{name}(#{parts.join(',')})" : name
      end
    end

    def condition : String?
      @conditions.size > 1 ? @conditions.join(", ") : @conditions.first?
    end

    def label : String
      @conditions.empty? ? name : "#{name} [#{condition}]"
    end

    def description : String
      "#{label} (#{location})"
    end
  end
end
