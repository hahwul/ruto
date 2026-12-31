require "./task"

module Ruto
  module Parser
    private NAME       = "[A-Za-z0-9_][A-Za-z0-9_.+-]*"
    private HEADER     = /\A(#{NAME})[ \t]*(?:\[([^\[\]]*)\][ \t]*)?:(.*)\z/
    private DEPENDENCY = /\A#{NAME}\z/

    def self.valid_name?(value : String) : Bool
      DEPENDENCY.matches?(value)
    end

    def self.parse(source : String | IO, filename : String = "Rutofile", *, include_commands : Bool = true) : Array(Task)
      tasks = [] of Task
      each_task(source, filename, include_commands: include_commands) { |task| tasks << task }
      tasks
    end

    # Keep declaration order and the first description for each name.
    def self.listing(source : String | IO, filename : String = "Rutofile") : Hash(String, String?)
      entries = {} of String => String?
      each_task(source, filename, include_commands: false) { |task| entries[task.name] ||= task.doc }
      entries
    end

    # Inspection still validates the whole file. Track the position in the
    # body independently so it need not retain any shell text or locations.
    def self.each_task(source : String | IO, filename : String, *, include_commands : Bool, & : Task ->) : Nil
      current = nil
      body = :empty
      indent = nil
      comments = [] of String
      source.each_line.with_index(1) do |line, number|
        if !line.valid_encoding? || line.includes?('\0')
          raise Error.new("#{filename}:#{number}: expected UTF-8 text without NUL bytes")
        end

        line = line.lchop('\uFEFF') if number == 1
        text = line.lstrip(" \t")
        if line.starts_with?('#')
          comments << line.lchop('#').strip
          next
        end
        if text.empty? || text.starts_with?('#')
          comments.clear
          next
        end

        if text == line
          yield finish(current, body) if current
          doc = comments.empty? ? nil : comments.join(' ').strip.presence
          current = parse_header(text, "#{filename}:#{number}", doc)
          body = :empty
          indent = nil
        elsif current
          width = line.bytesize - text.bytesize
          indent ||= line.byte_slice(0, width)
          if width != indent.bytesize || !line.starts_with?(indent) || (indent.includes?(' ') && indent.includes?('\t'))
            raise Error.new("#{filename}:#{number}: inconsistent indentation at column #{width + 1}. " \
                            "Use the same spaces or tabs throughout '#{current.name}'")
          end
          # A separated colon can be a shell argument, as in "echo :".
          if text.includes?(':') && (header = HEADER.match(text.partition('#').first)) &&
             (header[2]? || header[0].matches?(/\S:/)) &&
             header[3].split.all? { |dep| DEPENDENCY.matches?(dep) }
            raise Error.new("#{filename}:#{number}: unexpected indentation before task '#{header[1]}'. " \
                            "Start task headers at the left margin")
          end
          if text.starts_with?('?')
            location = "#{filename}:#{number}"
            check = parse_check(current, text, location, body)
            current.check = Command.new(check, location) if include_commands
            body = :check
          else
            current.commands << Command.new(text, "#{filename}:#{number}") if include_commands
            body = :commands
          end
        else
          raise Error.new("#{filename}:#{number}: unexpected indentation. Start a task at the left margin with 'name:'")
        end
        comments.clear
      end
      yield finish(current, body) if current
    end

    private def self.finish(task : Task, body : Symbol) : Task
      if body == :check || (body == :empty && task.dependencies.empty?)
        raise Error.new("#{task.location}: '#{task.label}' has no body. Add an indented command")
      end
      task
    end

    private def self.parse_header(text : String, location : String, doc : String?) : Task
      header = text.partition('#').first
      unless match = HEADER.match(header)
        raise Error.new("#{location}: invalid task header #{header.inspect}. " \
                        "Expected 'name [executable]: dependencies'. Indent shell commands")
      end

      conditions = [] of String
      if raw = match[2]?
        seen = Set(String).new if raw.includes?(',')
        raw.split(',') do |item|
          value = item.strip
          unless valid_name?(value) || value.in?("os:linux", "os:macos", "os:windows") ||
                 value.matches?(/\Afile:[a-zA-Z0-9_.+\-][a-zA-Z0-9_.+\/\-]*\z/)
            raise Error.new("#{location}: invalid task header. Expected 'name [executable]: dependencies'. " \
                            "Use comma-separated tools, os:linux, os:macos, os:windows, or file:path")
          end
          # All OS values occupy the same slot, unlike tools and files.
          if seen && !seen.add?(value.starts_with?("os:") ? "os:" : value)
            raise Error.new("#{location}: duplicate or conflicting condition '#{value}'")
          end
          conditions << value
        end
      end
      dependencies = match[3].split
      dependencies.each do |name|
        unless DEPENDENCY.matches?(name)
          raise Error.new("#{location}: invalid dependency '#{name}'. Separate task names with spaces")
        end
      end
      Task.new(match[1], conditions, dependencies, location, doc)
    end

    private def self.parse_check(task : Task, text : String, location : String, body : Symbol) : String
      unless body == :empty
        raise Error.new("#{location}: a '?' check is allowed only once, before the first command of '#{task.name}'")
      end
      check = text.lchop('?').lstrip(" \t")
      if check.empty? || check.starts_with?('#')
        raise Error.new("#{location}: missing check command. Write '? command' before the body")
      end
      check
    end
  end
end
