require "./parser"

module Ruto
  module ProjectFile
    # Use the directory containing the actual declaration file for both PATH
    # lookups and commands. Restore the caller's directory on every exit.
    def self.open(file : String?, &)
      path = file || discover
      unless File.info(path).file?
        raise Error.new("#{path} must be a regular file. Run 'ruto' in the project directory")
      end

      Dir.cd(File.dirname(path)) do
        yield File.basename(path), path
      end
    rescue File::NotFoundError
      raise Error.new("#{path || file || "Rutofile"} not found. Check the file name or pass -f FILE")
    rescue ex : File::Error
      raise Error.new("cannot open #{path || file || "Rutofile"}: #{ex.message}")
    rescue ex : IO::Error
      raise Error.new("cannot read #{path || file || "Rutofile"}: #{ex.message}")
    end

    private def self.discover : String
      dir = start = Dir.current
      loop do
        path = File.join(dir, "Rutofile")
        # Stop at the closest entry, even if it is a broken link or directory.
        begin
          File.info(path, follow_symlinks: false)
          return dir == start ? "Rutofile" : path
        rescue File::NotFoundError
          parent = File.dirname(dir)
          break if parent == dir
          dir = parent
        end
      end
      raise Error.new("Rutofile not found. Create one in this directory or an ancestor, or pass -f FILE")
    end
  end
end
