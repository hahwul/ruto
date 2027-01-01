require "random/secure"
require "./parser"

module Ruto
  module ProjectFile
    private DEFAULT = "Rutofile"
    private STARTER = "hello:\n    echo 'Hello, Ruto!'\n"

    def self.empty_hint(label : String) : String
      "No tasks defined in #{label}. Add a task like this\n\n#{STARTER}"
    end

    def self.init(file : String?) : String
      path = file || DEFAULT
      if !file && (existing = local_name("."))
        raise Error.new("#{existing} already exists. Choose a new path with -f FILE")
      end
      # Creating the link is atomic and also rejects dangling symlinks.
      stage(path, STARTER) { |temp| File.link(temp, path) }
      path
    rescue File::AlreadyExistsError
      raise Error.new("#{path} already exists. Choose a new path with -f FILE")
    rescue ex : IO::Error
      raise Error.new("cannot create #{path}: #{ex.message}")
    end

    def self.format(file : String, label : String, check : Bool) : Bool
      path = File.realpath(file)
      source = File.read(path)
      # Validate first. Rebuild headers from parsed data and leave all bytes
      # after the command prefix alone, including trailing shell whitespace.
      headers = formatted_headers(source, label).each
      formatted = String.build(source.bytesize) do |io|
        io << '\uFEFF' if source.starts_with?('\uFEFF')
        source.lchop('\uFEFF').each_line do |line|
          text = line.lstrip(" \t")
          if text.empty?
            io.puts
          elsif line.starts_with?('#')
            io.puts line
          elsif text == line
            io << headers.next.as(String)
            if idx = line.index('#')
              io << "  " << line[idx..]
            end
            io.puts
          else
            io << "    "
            if text.starts_with?('?')
              io << "? "
              text = text.lchop('?').lstrip(" \t")
            end
            io.puts text
          end
        end
      end
      return false if source == formatted
      if check
        command = label == DEFAULT ? "ruto --fmt" : Process.quote(["ruto", "-f", label, "--fmt"])
        raise Error.new("#{label} needs formatting. To format it, run\n  #{command}")
      end
      stage(path, formatted, File.info(path).permissions.value) do |temp|
        raise Error.new("#{label} changed while formatting. Try again") unless File.read(path) == source
        File.rename(temp, path)
      end
      true
    end

    # Only the normalized header needs to survive until the second pass.
    private def self.formatted_headers(source : String, label : String) : Array(String)
      headers = [] of String
      Parser.each_task(source, label, include_commands: false) do |task|
        headers << String.build do |io|
          io << task.label << ':'
          task.dependencies.each { |dep| io << ' ' << dep }
        end
      end
      headers
    end

    private def self.stage(path, contents, permissions = nil, &)
      # Create a regular file inside a private directory so the OS applies
      # the caller's umask on init. Only formatting restores an existing mode.
      dir = File.join(File.dirname(path), ".ruto-#{Random::Secure.hex(12)}")
      temp = File.join(dir, DEFAULT)
      Dir.mkdir(dir, 0o700)
      begin
        # Some masks also remove directory traversal for the owner.
        File.chmod(dir, 0o700)
        File.write(temp, contents)
        File.chmod(temp, permissions) if permissions
        yield temp
      ensure
        File.delete?(temp)
        Dir.delete(dir)
      end
    end

    # Use the directory containing the actual declaration file for both PATH
    # lookups and commands. Restore the caller's directory on every exit.
    def self.open(file : String?, &)
      invocation_dir = Dir.current
      path = file || discover(invocation_dir)
      unless File.info(path).file?
        raise Error.new("#{path} must be a regular file. Run 'ruto' in the project directory")
      end

      Dir.cd(File.dirname(path)) do
        yield File.basename(path), path, invocation_dir
      end
    rescue File::NotFoundError
      if file && !File.info?(file, follow_symlinks: false) && Dir.exists?(File.dirname(file))
        raise Error.new("#{file} not found. Check the path or create a starter with\n  #{Ruto.invocation(file)} --init")
      end
      raise Error.new("#{path || file || DEFAULT} not found. Check the file name or pass -f FILE")
    rescue ex : File::Error
      raise Error.new("cannot open #{path || file || DEFAULT}: #{ex.message}")
    rescue ex : IO::Error
      raise Error.new("I/O error while processing #{path || file || DEFAULT}: #{ex.message}")
    end

    private def self.discover(start : String) : String
      dir = start
      loop do
        if name = local_name(dir)
          return dir == start ? name : File.join(dir, name)
        end
        parent = File.dirname(dir)
        break if parent == dir
        dir = parent
      end
      raise Error.new("Rutofile not found. Run 'ruto --init' to create one here or use -f FILE")
    end

    # Match entries before validating them so a broken link or directory
    # never causes a task from an ancestor to run instead.
    private def self.local_name(dir : String) : String?
      path = File.join(dir, DEFAULT)
      if entry = File.info?(path, follow_symlinks: false)
        {% if flag?(:darwin) %}
          # Recover the spelling on case-insensitive volumes without scanning
          # the directory. A symlink's target can have an unrelated name.
          return File.basename(File.realpath(path)) unless entry.symlink?
        {% else %}
          return DEFAULT
        {% end %}
      end

      matches = [] of String
      Dir.each_child(dir) do |name|
        next unless name.bytesize == DEFAULT.bytesize
        return DEFAULT if name == DEFAULT
        matches << name if name.compare(DEFAULT, case_insensitive: true, options: :ascii) == 0
      end
      if matches.size > 1
        raise Error.new("multiple Rutofiles in #{dir}: #{matches.sort.join(", ")}. Choose one with -f FILE")
      end
      matches.first?
    end
  end
end
