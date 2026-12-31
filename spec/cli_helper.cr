require "./spec_helper"

class Project
  # Compile once per suite so a missing or stale bin/ruto never changes a test.
  private BUILD_DIR = File.tempname("ruto-build", nil)
  BINARY    = File.join(BUILD_DIR, "ruto")
  EXAMPLE   = File.read(File.expand_path("../examples/hello/Rutofile", __DIR__))

  Spec.before_suite do
    Dir.mkdir(BUILD_DIR, 0o700)
    source = File.expand_path("../src/ruto.cr", __DIR__)
    status = Process.run("crystal", ["build", source, "-o", BINARY], output: :inherit, error: :inherit)
    raise "Could not build ruto for integration tests" unless status.success?
  end

  Spec.after_suite { FileUtils.rm_rf(BUILD_DIR) }

  getter dir : String
  getter path : String

  record Result, code : Int32, output : String, error : String

  def self.open(source : String? = nil, & : Project ->)
    with_temp_dir do |dir|
      File.write(File.join(dir, "Rutofile"), source) if source
      yield new(dir)
    end
  end

  def initialize(@dir : String)
    @path = File.join(@dir, "tools")
    Dir.mkdir(@path)
  end

  def tool(name : String, body = "exit 0")
    script = <<-SH
      #!/bin/sh
      printf '%s\\n' "#{name}${1:+ }$*" >>calls
      #{body}
      SH
    File.write(File.join(@path, name), script, perm: 0o700)
  end

  def run(*args, input : String = "", cwd : String = @dir, path : String = @path) : Result
    run(Array(String).new.concat(args), input: input, cwd: cwd, path: path)
  end

  def run(args : Array(String), input : String = "", cwd : String = @dir, path : String = @path) : Result
    output = IO::Memory.new
    error = IO::Memory.new
    status = Process.run(BINARY, args, chdir: cwd, clear_env: true,
      env: {"PATH" => path}, input: IO::Memory.new(input), output: output, error: error)
    Result.new(status.exit_code, output.to_s, error.to_s)
  end

  def calls : Array(String)
    file = File.join(@dir, "calls")
    File.exists?(file) ? File.read_lines(file) : [] of String
  end
end
