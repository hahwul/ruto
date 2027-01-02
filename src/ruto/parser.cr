require "./task"
require "./task_list"

module Ruto
  module Parser
    def self.valid_name?(value : String) : Bool
      # Task names, dependencies and executables share one ASCII alphabet.
      return false if value.empty? || value.byte_at(0).chr.in?('.', '+', '-')
      value.each_byte do |byte|
        char = byte.chr
        return false unless char.ascii_alphanumeric? || char.in?('_', '.', '+', '-')
      end
      true
    end

    def self.tool_list(value : String) : Set(String)
      tools = value.split(',').map(&.strip)
      unless tools.all? { |name| Parser.valid_name?(name) }
        raise Error.new("expected comma-separated executable names, for example crystal,docker")
      end
      tools.to_set
    end

    # A task name retains the commands for all candidates of that task only.
    def self.parse(source : String | IO, filename : String = "Rutofile", *,
                   include_commands : Bool | String = true, include_docs : Bool = true) : Array(Task)
      tasks = [] of Task
      aliases = each_task(source, filename, include_commands: include_commands, include_docs: include_docs) { |task| tasks << task }
      # Only a late alias can have earlier bodies that were not retained.
      if include_commands.is_a?(String) && (target = aliases[include_commands]?)
        first = tasks.find! { |task| task.name == target }
        unless first.aliases.try(&.includes?(include_commands))
          source.rewind if source.is_a?(IO)
          tasks.clear
          aliases = each_task(source, filename, include_commands: target, include_docs: include_docs) { |task| tasks << task }
        end
      end
      # Resolve forward references after the last declaration. Formatting
      # uses each_task directly and keeps the spelling from the source.
      unless aliases.empty?
        tasks.each { |task| task.dependencies.map! { |dep| aliases[dep]? || dep } }
      end
      tasks
    end

    def self.listing(source : String | IO, filename : String = "Rutofile", *, include_commands : Bool = false) : TaskList
      list = TaskList.new
      hidden = Set(String).new
      aliases = each_task(source, filename, include_commands: include_commands, hidden: hidden) do |task|
        list.add(task, keep_candidate: include_commands)
      end
      list.hide(hidden) unless hidden.empty?
      aliases.each { |other, name| list.add_alias(name, other) unless hidden.includes?(name) }
      if include_commands && !aliases.empty?
        list.candidates.each_value do |variants|
          variants.each { |task| task.dependencies.map! { |dep| aliases[dep]? || dep } }
        end
      end
      list
    end

    # A later private declaration can hide an earlier group member.
    # Retain only grouped headers until visibility is known.
    def self.group_names(source : String | IO, filename : String = "Rutofile") : Set(String)
      hidden = Set(String).new
      list = TaskList.new
      each_task(source, filename, include_commands: false, include_docs: false, hidden: hidden) do |task|
        list.add_groups(task)
      end
      list.hide(hidden) unless hidden.empty?
      list.groups
    end

    # Inspection still validates the whole file. Track the position in the
    # body independently so it need not retain any shell text or locations.
    def self.each_task(source : String | IO, filename : String, *, include_commands : Bool | String,
                       formatter = nil, include_docs : Bool = true, hidden : Set(String)? = nil, & : Task ->) : Hash(String, String)
      current = nil
      keep_commands = false
      body = :empty
      indent_width = nil
      indent_byte = nil
      comments = [] of String
      groups = nil
      pending_aliases = nil
      private_task = false
      argument_spec = nil
      watch_patterns = nil
      aliases = {} of String => String
      names = Set(String).new
      # Formatting needs the original line ending for a byte-exact check.
      source.each_line(chomp: formatter.nil?).with_index(1) do |raw, number|
        line = formatter && raw.ends_with?('\n') ? raw.chomp : raw
        if !line.valid_encoding? || line.includes?('\0')
          raise Error.new("#{filename}:#{number}: expected UTF-8 text without NUL bytes")
        end

        line = line.lchop('\uFEFF') if number == 1
        if line.starts_with?('#')
          formatter.try &.line(raw, line, 0)
          # Annotations still affect names and validation in every mode.
          next if !include_docs && !line.includes?('@')
          comment = comment_value(line, 1)
          if comment == "@group" || comment.starts_with?("@group ") || comment.starts_with?("@group\t")
            group = comment_value(comment, "@group".bytesize)
            if group.empty? || group.starts_with?('-') || group.matches?(/[[:cntrl:]]/)
              raise Error.new("#{filename}:#{number}: invalid group name. Use '# @group Development' above a task")
            end
            (groups ||= [] of String) << group
          elsif comment == "@alias" || comment.starts_with?("@alias ") || comment.starts_with?("@alias\t")
            other = comment_value(comment, "@alias".bytesize)
            unless valid_name?(other)
              raise Error.new("#{filename}:#{number}: invalid alias. Use '# @alias b' above a task")
            end
            (pending_aliases ||= {} of String => Int32)[other] = number
          elsif comment == "@args" || comment.starts_with?("@args ") || comment.starts_with?("@args\t")
            (argument_spec ||= ArgumentSpec.new).add_count(comment_value(comment, "@args".bytesize), "#{filename}:#{number}")
          elsif comment == "@arg" || comment.starts_with?("@arg ") || comment.starts_with?("@arg\t")
            (argument_spec ||= ArgumentSpec.new).add_constraint(comment_value(comment, "@arg".bytesize), "#{filename}:#{number}")
          elsif comment == "@watch" || comment.starts_with?("@watch ") || comment.starts_with?("@watch\t")
            patterns = comment_value(comment, "@watch".bytesize).split
            if patterns.empty? || !patterns.all? { |pattern| valid_watch_pattern?(pattern) }
              raise Error.new("#{filename}:#{number}: expected relative file patterns. Use '# @watch src/**/*.cr !src/generated/**'")
            end
            (watch_patterns ||= [] of String).concat(patterns)
          elsif comment == "@private"
            private_task = true
          elsif comment.starts_with?("@private ") || comment.starts_with?("@private\t")
            raise Error.new("#{filename}:#{number}: use '# @private' without a value above a task")
          elsif include_docs
            comments << comment
          end
          next
        end
        # Locate the body without copying shell text that inspection discards.
        width = line.to_slice.index { |byte| byte != ' '.ord && byte != '\t'.ord }
        if !width || line.byte_at(width) == '#'.ord
          if width && current && body != :commands && line.to_slice[width + 1]? == '!'.ord
            raise Error.new("#{filename}:#{number}: unsupported indented shebang in '#{current.name}'. " \
                            "Each line starts a fresh shell. Move the body to a script and call it from the task")
          end
          formatter.try &.line(raw, line, width)
          comments.clear
          groups = nil
          pending_aliases = nil
          private_task = false
          argument_spec = nil
          watch_patterns = nil
          next
        end

        if width.zero?
          yield finish(current, body) if current
          doc = comments.size > 1 ? comments.join(' ').strip.presence : comments.first?.try(&.presence)
          current = parse_header(line, filename, number, doc, groups, pending_aliases.try(&.keys))
          current.argument_spec = argument_spec
          current.watch_patterns = watch_patterns
          hidden.try &.add(current.name) if private_task
          if owner = aliases[current.name]?
            raise Error.new("#{current.location}: task '#{current.name}' conflicts with an alias for '#{owner}'")
          end
          first_declaration = names.add?(current.name)
          pending_aliases.try &.each do |other, line_number|
            if names.includes?(other)
              raise Error.new("#{filename}:#{line_number}: alias '#{other}' conflicts with a task name")
            end
            if (owner = aliases[other]?) && owner != current.name
              raise Error.new("#{filename}:#{line_number}: alias '#{other}' already belongs to '#{owner}'")
            end
            aliases[other] = current.name
            # A first-route alias is known before reading any of its commands.
            include_commands = current.name if first_declaration && include_commands == other
          end
          keep_commands = include_commands.is_a?(String) ? include_commands == current.name : include_commands
          body = :empty
          indent_width = nil
          indent_byte = nil
        elsif current
          indent_width ||= width
          indent_byte ||= line.byte_at(0)
          if width != indent_width || !line.to_slice[0, width].all? { |byte| byte == indent_byte }
            raise Error.new("#{filename}:#{number}: inconsistent indentation at column #{width + 1}. " \
                            "Use the same spaces or tabs throughout '#{current.name}'")
          end
          # A separated colon can be a shell argument, as in "echo :".
          if line.byte_index(':', width + 1) && (header = header_parts(before_comment(line), width)) &&
             valid_dependencies?(header[2])
            raise Error.new("#{filename}:#{number}: unexpected indentation before task '#{header[0]}'. " \
                            "Start task headers at the left margin")
          end
          if line.ends_with?('\\') || line.includes?("<<")
            if problem = multiline_shell(line, width)
              raise Error.new("#{filename}:#{number}: unsupported shell #{problem}. " \
                              "Each line starts a fresh shell. Use a single line or an external script")
            end
          end
          if line.byte_at(width) == '?'.ord
            check = parse_check(current, line.byte_slice(width + 1), filename, number, body)
            current.check = Command.new(check, filename, number) if keep_commands
            body = :check
          else
            current.commands << Command.new(line.byte_slice(width), filename, number) if keep_commands
            body = :commands
          end
        else
          raise Error.new("#{filename}:#{number}: unexpected indentation. Start a task at the left margin with 'name:'")
        end
        formatter.try &.line(raw, line, width, width.zero? ? current : nil)
        comments.clear
        groups = nil
        pending_aliases = nil
        private_task = false
        argument_spec = nil
        watch_patterns = nil
      end
      yield finish(current, body) if current
      aliases
    end

    private def self.valid_watch_pattern?(pattern : String) : Bool
      path = pattern.lchop('!').lchop("./")
      # Keep includes and exclusions in the same small glob language.
      !path.matches?(/[!:\\\[\]{}[:cntrl:]]/) &&
        path.split('/').none? { |part| part.in?("", ".", "..") }
    end

    # Skip common padding before taking a slice, then let strip handle
    # any Unicode whitespace and trailing spaces.
    private def self.comment_value(text : String, start : Int32) : String
      while start < text.bytesize && text.byte_at(start).in?(' '.ord, '\t'.ord)
        start += 1
      end
      text.byte_slice(start).strip
    end

    private def self.finish(task : Task, body : Symbol) : Task
      if body == :check || (body == :empty && task.dependencies.empty?)
        raise Error.new("#{task.location}: '#{task.label}' has no body. Add an indented command")
      end
      task
    end

    private def self.before_comment(line : String) : String
      (index = line.byte_index('#')) ? line.byte_slice(0, index) : line
    end

    # Only ASCII delimiters can end a field. Colons inside conditions
    # belong to os: or file:, and brackets after the colon are dependencies
    # to validate separately. Indented "echo :" remains a shell command.
    private def self.header_parts(header : String, start = 0)
      return unless colon = header.byte_index(':', start)
      if (open = header.byte_index('[', start)) && open < colon
        return unless close = header.byte_index(']', open + 1)
        raw = header.byte_slice(open + 1, close - open - 1)
        return if raw.includes?('[')
        colon = close + 1
        while colon < header.bytesize && header.byte_at(colon).in?(' '.ord, '\t'.ord)
          colon += 1
        end
        return unless colon < header.bytesize && header.byte_at(colon) == ':'.ord
        name_end = open
      else
        name_end = colon
      end
      if start.zero? || raw
        while name_end > start && header.byte_at(name_end - 1).in?(' '.ord, '\t'.ord)
          name_end -= 1
        end
      end
      name = header.byte_slice(start, name_end - start)
      return unless valid_name?(name)
      {name, raw, header.byte_slice(colon + 1)}
    end

    private def self.parse_dependency(token : String) : Tuple(String, Array(String)?)?
      return {token, nil} if valid_name?(token)
      return unless token.ends_with?(')') && (open = token.byte_index('('))
      name = token.byte_slice(0, open)
      return unless valid_name?(name)
      parts = token.byte_slice(open + 1, token.bytesize - open - 2).split(',')
      return if parts.count("$@") > 1
      return unless parts.all? { |part| part == "$@" || part.matches?(/\A[a-zA-Z0-9_.+\/:=-]+\z/) }
      {name, parts}
    end

    private def self.valid_dependencies?(tail : String) : Bool
      tail.split { |dep| return false unless parse_dependency(dep) }
      true
    end

    private def self.parse_header(text : String, filename : String, number : Int32, doc : String?, groups : Array(String)?, aliases : Array(String)?) : Task
      header = before_comment(text)
      unless parts = header_parts(header)
        raise Error.new("#{filename}:#{number}: invalid task header #{header.inspect}. " \
                        "Expected 'name [executable]: dependencies'. Indent shell commands")
      end

      name, raw, tail = parts
      conditions = raw ? parse_conditions(raw, filename, number) : [] of String
      # Stop at the first malformed name even on very wide headers.
      dependencies = [] of String
      arguments = nil
      tail.split do |token|
        unless edge = parse_dependency(token)
          raise Error.new("#{filename}:#{number}: invalid dependency '#{token}'. " \
                          "Separate task names with spaces and use literals or one $@ as in task(quick,$@)")
        end
        dep, parts = edge
        (arguments ||= {} of Int32 => Array(String))[dependencies.size] = parts if parts
        dependencies << dep
      end
      Task.new(name, conditions, dependencies, filename, doc, groups, aliases, line: number, dependency_arguments: arguments)
    end

    private def self.parse_conditions(raw : String, filename : String, number : Int32) : Array(String)
      return [raw] if valid_name?(raw)
      conditions = [] of String
      has_os = false
      seen = nil
      raw.split(',') do |item|
        value = item.strip
        unless valid_name?(value) || value.in?("os:linux", "os:macos", "os:windows") ||
               value.matches?(/\Afile:[a-zA-Z0-9_.+\-][a-zA-Z0-9_.+\/\-]*\z/)
          raise Error.new("#{filename}:#{number}: invalid task header. Expected 'name [executable]: dependencies'. " \
                          "Use comma-separated tools, os:linux, os:macos, os:windows, or file:path")
        end
        # A linear check is cheaper for the usual short list. Index
        # longer lists once, keeping all OS values in the same slot.
        seen = conditions.to_set if conditions.size == 4
        os = value.starts_with?("os:")
        duplicate = seen ? !seen.add?(value) : conditions.includes?(value)
        if duplicate || (os && has_os)
          raise Error.new("#{filename}:#{number}: duplicate or conflicting condition '#{value}'")
        end
        has_os ||= os
        conditions << value
      end
      conditions
    end

    # Only scan possible multiline constructs. Command substitutions have
    # their own quotes even inside double quotes. Keep nesting iterative.
    private def self.multiline_shell(line : String, index : Int32) : String?
      bytes = line.to_slice
      index += 1 if bytes[index] == '?'.ord
      contexts = [] of Tuple(Char, Char?, Bool)
      quote = nil
      expression = false
      boundary = true
      while index < bytes.size
        char = bytes[index].chr
        index += 1
        following = bytes[index]?
        if quote == '\''
          quote = nil if char == quote
        elsif char == '\\'
          return "line continuation" if !quote && index == bytes.size
          index += 1
        elsif char == quote
          quote = nil
        elsif char == '$' && (following == '('.ord || following == '{'.ord)
          index += 1
          parameter = following == '{'.ord
          contexts << {parameter ? '}' : ')', quote, expression}
          quote = nil
          expression = parameter || bytes[index]? == '('.ord
        elsif char == '`' && (quote || contexts.last?.try(&.first) != char)
          contexts << {char, quote, expression}
          quote = nil
          expression = false
        elsif quote
          next
        elsif char.in?('\'', '"')
          quote = char
        elsif contexts.last?.try(&.first) == char
          _, quote, expression = contexts.pop
        elsif char == '('
          contexts << {')', quote, expression}
          expression ||= following == '('.ord
        elsif char == '#' && boundary && !expression
          return nil
        elsif char == '<' && following == '<'.ord && !expression
          # A here-string supplies its input on the same line.
          return "here-document" unless bytes[index + 1]? == '<'.ord
          index += 2
        end
        boundary = char.in?(' ', '\t', ';', '|', '&', '(', ')', '<', '>')
      end
      nil
    end

    private def self.parse_check(task : Task, text : String, filename : String, number : Int32, body : Symbol) : String
      unless body == :empty
        raise Error.new("#{filename}:#{number}: a '?' check is allowed only once, before the first command of '#{task.name}'")
      end
      check = text.lstrip(" \t")
      if check.empty? || check.starts_with?('#')
        raise Error.new("#{filename}:#{number}: missing check command. Write '? command' before the body")
      end
      check
    end
  end
end
