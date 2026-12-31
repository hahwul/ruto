require "./task"

module Ruto
  module Parser
    private NAME       = "[A-Za-z0-9_][A-Za-z0-9_.+-]*"
    private HEADER     = /\A(#{NAME})[ \t]*(?:\[(#{NAME})\][ \t]*)?:(.*)\z/
    private DEPENDENCY = /\A#{NAME}\z/

    def self.parse(source : String | IO, filename : String = "Rutofile") : Array(Task)
      tasks = [] of Task
      each_task(source, filename) { |task| tasks << task }
      tasks
    end

    # Keep declaration order and the first description for each name. Discard
    # completed bodies while still checking the syntax of the entire file.
    def self.listing(source : String | IO, filename : String = "Rutofile") : Hash(String, String?)
      entries = {} of String => String?
      each_task(source, filename) { |task| entries[task.name] ||= task.doc }
      entries
    end

    private def self.each_task(source, filename, & : Task ->) : Nil
      current = nil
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

        location = "#{filename}:#{number}"
        if text == line
          yield finish(current) if current
          doc = comments.empty? ? nil : comments.join(' ').strip.presence
          current = parse_header(text, location, doc)
          indent = nil
        elsif current
          prefix = line.byte_slice(0, line.bytesize - text.bytesize)
          if (prefix.includes?(' ') && prefix.includes?('\t')) || (indent && indent != prefix)
            raise Error.new("#{location}: inconsistent indentation at column #{prefix.bytesize + 1}. " \
                            "Use the same spaces or tabs throughout '#{current.name}'")
          end
          indent = prefix
          # A separated colon can be a shell argument, as in "echo :".
          if text.includes?(':') && (header = HEADER.match(text.partition('#').first)) &&
             (header[2]? || header[0].matches?(/\S:/)) &&
             header[3].split.all? { |dep| DEPENDENCY.matches?(dep) }
            raise Error.new("#{location}: unexpected indentation before task '#{header[1]}'. " \
                            "Start task headers at the left margin")
          end
          parse_command(current, text, location)
        else
          raise Error.new("#{location}: unexpected indentation. Start a task at the left margin with 'name:'")
        end
        comments.clear
      end
      yield finish(current) if current
    end

    private def self.finish(task : Task) : Task
      if task.commands.empty? && (task.check || task.dependencies.empty?)
        raise Error.new("#{task.location}: '#{task.label}' has no body. Add an indented command")
      end
      task
    end

    private def self.parse_header(text : String, location : String, doc : String?) : Task
      header = text.partition('#').first
      unless match = HEADER.match(header)
        raise Error.new("#{location}: invalid task header #{header.inspect}. " \
                        "Expected 'name [executable]: dependencies' with at most one executable name. Indent shell commands")
      end

      dependencies = match[3].split
      dependencies.each do |name|
        unless DEPENDENCY.matches?(name)
          raise Error.new("#{location}: invalid dependency '#{name}'. Separate task names with spaces")
        end
      end
      Task.new(match[1], match[2]?, dependencies, location, doc)
    end

    private def self.parse_command(task : Task, text : String, location : String) : Nil
      # Only the indentation and optional check marker belong to the DSL.
      unless text.starts_with?('?')
        task.commands << Command.new(text, location)
        return
      end

      if task.check || !task.commands.empty?
        raise Error.new("#{location}: a '?' check is allowed only once, before the first command of '#{task.name}'")
      end
      check = text.lchop('?').lstrip(" \t")
      if check.empty? || check.starts_with?('#')
        raise Error.new("#{location}: missing check command. Write '? command' before the body")
      end
      task.check = Command.new(check, location)
    end
  end
end
