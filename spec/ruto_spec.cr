require "./cli_helper"

describe "ruto CLI" do
  it "prints help and version without a Rutofile" do
    Project.open do |project|
      help = project.run("--help")
      help.code.should eq(0)
      help.output.should contain("ruto --dry-run TASK")
      help.output.should contain("ruto --why TASK [--tools TOOLS]")
      version = project.run("--version")
      version.code.should eq(0)
      version.output.should eq("ruto 0.2.0\n")
    end
  end

  it "explains a missing Rutofile" do
    Project.open do |project|
      result = project.run
      result.code.should eq(2)
      result.error.should contain("Rutofile not found")
      result.error.should contain("ruto --init")
      name = "Team's tasks"
      result = project.run("-f", name)
      result.error.should contain(Process.quote(["ruto", "-f", name, "--init"]))
      result.output.should be_empty
      File.exists?(File.join(project.dir, name)).should be_false
    end
  end

  it "helps with an empty project without adding task names to machine output" do
    Project.open("# No tasks yet\n") do |project|
      result = project.run
      result.code.should eq(0)
      result.output.should be_empty
      result.error.should contain("No tasks defined in Rutofile")
      result.error.should contain("hello:\n    echo")
      result = project.run("--list", "--json")
      JSON.parse(result.output).as_a.should be_empty
      result.error.should be_empty
      project.run("--complete", "").error.should be_empty
      project.run("--doctor").output.should contain("No tasks defined in Rutofile")
      project.run("hello").error.should contain("No tasks defined in Rutofile")
    end
  end

  it "suggests the separator when a task receives a flag meant for its command" do
    Project.open("test:\n  echo \"$@\"") do |project|
      %w[-v --help --filter].each do |flag|
        result = project.run("test", flag)
        result.code.should eq(2)
        result.output.should be_empty
        result.error.should contain("ruto test -- #{flag}")
        project.run("test", "--", flag).output.should eq("#{flag}\n")
      end
      project.run("--unknown", "test").error.should_not contain("ruto test --")
      project.run("--list", "test").error.should contain("ruto --show test")
    end
  end

  it "distinguishes a misspelled Ruto option from a task argument" do
    Project.open("build:\n  log build") do |project|
      project.tool("log")
      %w[--dry-rn --dyr-run --dry-urn --dry --dry-r -dry-run --dryrun=yes].each do |flag|
        typo = project.run("build", flag)
        typo.code.should eq(2)
        typo.error.should contain("Did you mean '--dry-run'?")
        typo.error.should_not contain("build -- ")
      end
      assigned = project.run("build", "--dry-run=false")
      assigned.code.should eq(2)
      assigned.error.should contain("--dry-run takes no value")
      assigned.error.should_not contain("build -- ")
      project.run("--show", "build", "--bad").error.should_not contain("build -- --bad")
      project.run("--help", "build").error.should contain("ruto --show build")
      project.run("build", "-k").error.should contain("ruto build -- -k")
      project.calls.should be_empty
    end
  end

  it "does not suggest executing a task for malformed inspection flags" do
    Project.open("release:\n  log release \"$@\"") do |project|
      project.tool("log")
      %w[--why --show --doctor --tree --web --list --json].each do |flag|
        result = project.run("release", "#{flag}=release")
        result.code.should eq(2)
        result.error.should contain("#{flag} takes no value")
        result.error.should_not contain("ruto release --")
      end
      typo = project.run("release", "--doctr=release")
      typo.error.should contain("Did you mean '--doctor'?")
      typo.error.should_not contain("ruto release --")
      project.run("release", "--filter=fast").error.should contain("ruto release -- --filter=fast")
      project.calls.should be_empty
      project.run("release", "--", "--why=release").code.should eq(0)
      project.calls.should eq(["log release --why=release"])
    end
  end

  it "never suggests running a command with later Ruto options dropped" do
    Project.open("release:\n  log release") do |project|
      project.tool("log")
      [%w[--dry-run], %w[--using docker], %w[-f Another], %w[-- private-value]].each do |tail|
        result = project.run(["release", "--filter"] + tail)
        result.code.should eq(2)
        result.error.should contain("Ruto options")
        result.error.should contain("'--'")
        result.error.should_not contain("ruto release -- --filter")
        result.error.should_not contain("private-value")
      end
      preview = project.run("--dry-run", "release", "--filter")
      preview.error.should contain("ruto --dry-run release -- --filter")
      project.calls.should be_empty
    end
  end

  {% unless flag?(:win32) %}
    it "reports closed or unwritable output without an exception or false success" do
      Project.open("go:\n  :") do |project|
        [%q(exec "$1" --version >&-), %q(exec "$1" --list >&-), %q(exec "$1" --list 1<Rutofile)].each do |script|
          error = IO::Memory.new
          status = Process.run("/bin/sh", ["-c", script, "sh", Project::BINARY], chdir: project.dir, error: error)
          status.exit_code.should eq(2)
          error.to_s.should start_with("ruto │ Error     ")
          error.to_s.should_not contain("cannot read Rutofile")
          error.to_s.should_not contain("Unhandled exception")
        end
      end
    end

    it "keeps simulation output before an error when both streams are redirected" do
      Project.open("go [cc]:\n  cc") do |project|
        output = IO::Memory.new
        args = ["-c", %q(exec "$1" --tools sh --dry-run go 2>&1), "sh", Project::BINARY]
        status = Process.run("/bin/sh", args, chdir: project.dir, output: output)
        status.exit_code.should eq(2)
        output.to_s.should start_with("Simulated tools: sh\nruto │ Error     no runnable candidate")
      end
    end
  {% end %}

  it "rejects a directory in place of a regular Rutofile" do
    with_temp_dir do |dir|
      Dir.mkdir(File.join(dir, "Rutofile"))
      error = IO::Memory.new
      Process.run(Project::BINARY, chdir: dir, error: error).exit_code.should eq(2)
      error.to_s.should contain("Rutofile must be a regular file")
    end
  end

  it "prints no partial list when a later task has a syntax error" do
    Project.open("valid:\n  echo ok\nbad:\n  ?\n") do |project|
      result = project.run
      result.code.should eq(2)
      result.output.should be_empty
      result.error.should contain("Rutofile:4: missing check command")
    end
  end

  it "reads a BOM and CRLF from disk and keeps long shell lines intact" do
    text = "abc  " * 4096
    Project.open("\uFEFFshow:\r\n    printf '%s' '#{text}'\r\n") do |project|
      project.run.output.should eq("show\n")
      result = project.run("show")
      result.code.should eq(0)
      result.output.should eq(text)
    end
  end

  it "rejects invalid UTF-8 before a valid earlier command can run" do
    Project.open("run:\n  echo before\n  echo \x80\n") do |project|
      result = project.run("run")
      result.code.should eq(2)
      result.error.should contain("Rutofile:3: expected UTF-8")
      result.output.should be_empty
    end
  end

  it "explains an oversized shell argument and never runs later commands" do
    Project.open("run:\n    echo #{"a" * 2_100_000}\n    echo later") do |project|
      result = project.run("run")
      result.code.should eq(2)
      result.error.should contain("Rutofile:2: command or environment too large")
      result.error.should contain("script")
      result.output.should be_empty
    end
  end

  it "rejects invalid arguments before trying to load a file" do
    Project.open do |project|
      project.run("--dry-run").code.should eq(2)
      project.run("--list", "test").code.should eq(2)
      project.run("--unknown").error.should contain("unknown option")
      project.run("--oops", "build").error.should contain("unknown option '--oops'")
      project.run("--help", "test").code.should eq(2)
      project.run("--dry-run", "--version").code.should eq(2)
      project.run("--dry-run", "--show", "build").code.should eq(2)
      project.run("--doctor", "--lint").error.should contain("choose one action")
      project.run("--show").error.should contain("Usage: ruto --show TASK")
      project.run("--using").error.should contain("missing value")
      project.run("--file").error.should contain("missing value")
      project.run("--", "test").error.should contain("expected at least one task")
    end
  end

  it "requires a project for multi-task execution and preview" do
    Project.open do |project|
      [project.run("build", "test"), project.run("--dry-run", "build", "test")].each do |result|
        result.code.should eq(2)
        result.error.should contain("Rutofile not found")
      end
    end
  end

  it "lists names once in declaration order, regardless of available tools" do
    Project.open(Project::EXAMPLE) do |project|
      result = project.run
      result.code.should eq(0)
      result.output.lines.should eq(%w[fmt deps build test release])
      result.error.should be_empty
      project.calls.should be_empty
    end
  end

  it "runs a two-line task and keeps status messages out of stdout" do
    Project.open("hello:\n    echo 'Hello, Ruto!'") do |project|
      result = project.run("hello")
      result.code.should eq(0)
      result.output.should eq("Hello, Ruto!\n")
      result.error.should contain("hello")
    end
  end

  it "runs checks and commands beginning with a dash without passing them as shell options" do
    Project.open("run:\n  ? -ready \"$1\"\n  -build \"$1\"") do |project|
      project.tool("-ready", "exit 1")
      project.tool("-build")
      result = project.run("run", "--", "two words")
      result.code.should eq(0)
      project.calls.should eq(["-ready two words", "-build two words"])
    end
  end

  it "forwards stdin and stderr, preserves quoting, and uses a fresh shell per line" do
    source = <<-'RUTO'
      io:
          read -r line && printf '%s\n' "got: $line  # *"
          echo 'warning' >&2
          export SOME_VAR=ignored
          echo "${SOME_VAR:-fresh}"
      RUTO
    Project.open(source) do |project|
      result = project.run("io", input: "two  words\n")
      result.code.should eq(0)
      result.output.should eq("got: two  words  # *\nfresh\n")
      result.error.should contain("warning")
    end
  end

  {
    %w[crystal shards docker] => ["shards check", "shards install", "crystal build src/app.cr -o app"],
    %w[crystal shards]        => ["shards check", "shards install", "crystal build src/app.cr -o app"],
    %w[crystal docker]        => ["docker compose run --rm build"],
    %w[docker]                => ["docker compose run --rm build"],
  }.each do |tools, expected|
    it "selects the first complete build with #{tools.join(", ")} on PATH" do
      Project.open(Project::EXAMPLE) do |project|
        tools.each do |name|
          project.tool(name, %q(if [ "$1" = check ]; then exit 1; fi))
        end
        result = project.run("build")
        result.code.should eq(0)
        project.calls.should eq(expected)
        result.error.should contain(tools.includes?("shards") ? "build [crystal]" : "build [docker]")
      end
    end
  end

  it "explains every unavailable candidate when no tools are present" do
    Project.open(Project::EXAMPLE) do |project|
      result = project.run("build")
      result.code.should eq(2)
      result.error.should contain("no runnable candidate for 'build'")
      result.error.should contain("build [crystal] (Rutofile:8)")
      result.error.should contain("build [docker] (Rutofile:11)")
      result.error.should contain("PATH")
      project.calls.should be_empty
    end
  end

  it "reports a missing transitive tool and never starts an incomplete plan" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("crystal")
      result = project.run("build")
      result.code.should eq(2)
      result.error.should contain("deps [shards]")
      result.error.should contain("build [docker]")
      project.calls.should be_empty
    end
  end

  it "runs nothing from a rejected route, including checks on otherwise runnable tasks" do
    source = <<-RUTO
      ready:
          ? log check
          log ready
      unavailable [missing]:
          log unavailable
      build: ready unavailable
          log local
      build:
          log fallback
      RUTO
    Project.open(source) do |project|
      project.tool("log")
      project.run("build").code.should eq(0)
      project.calls.should eq(["log fallback"])
    end
  end

  it "returns 17 immediately on a local build failure without trying Docker" do
    Project.open(Project::EXAMPLE.sub(" -o app", " -o app\n    crystal later")) do |project|
      project.tool("crystal", "exit 17")
      project.tool("shards")
      project.tool("docker")
      result = project.run("build")
      result.code.should eq(17)
      result.error.should contain("Rutofile:9")
      result.error.should contain("ruto │ Failed    build [crystal] (exit 17)")
      project.calls.should eq(["shards check", "crystal build src/app.cr -o app"])
    end
  end

  it "checks only after prerequisites and skips just the satisfied task" do
    source = <<-RUTO
      build: deps test deps
          log build
      deps: init
          ? log check
          log install
      test: deps
          log test
      init:
          log init
      RUTO
    Project.open(source) do |project|
      project.tool("log")
      result = project.run("build")
      result.code.should eq(0)
      result.error.should contain("ruto │ Skipped   deps (check passed)")
      project.calls.should eq(["log init", "log check", "log test", "log build"])
    end
  end

  it "runs each body command in order after a nonzero check" do
    Project.open("x:\n  ? log check\n  log first\n  log second") do |project|
      project.tool("log", %q(if [ "$1" = check ]; then exit 7; fi))
      result = project.run("x")
      result.code.should eq(0)
      result.error.lines.first(3).should eq(["ruto │ Checking  x", "", "ruto │ Running   x"])
      result.error.should_not contain("check exited")
      project.calls.should eq(["log check", "log first", "log second"])
    end
  end

  it "stops all later dependencies, checks and commands when a prerequisite fails" do
    source = <<-RUTO
      first:
          log first
          exit 23
      second:
          log second
      all: first second
          ? log check
          log all
      RUTO
    Project.open(source) do |project|
      project.tool("log")
      result = project.run("all")
      result.code.should eq(23)
      result.error.should contain("Rutofile:3")
      project.calls.should eq(["log first"])
    end
  end

  it "distinguishes a shell exit of 2 from a Ruto planning error" do
    Project.open("run:\n  exit 2\nrun:\n  echo fallback") do |project|
      result = project.run("run")
      result.code.should eq(2)
      result.error.should contain("ruto │ Failed    run (exit 2)\n                 Rutofile:2")
      result.output.should be_empty
    end
  end

  it "uses the conventional exit status if the shell is terminated by a signal" do
    Project.open("run:\n  kill -TERM $$") do |project|
      result = project.run("run")
      result.code.should eq(143)
      result.error.should contain("ruto │ Failed    run (exit 143, SIGTERM)")
    end
  end

  it "aborts after a signalled check without executing the body or dependents" do
    Project.open("all: verify\n  log all\nverify:\n  ? kill -TERM $$\n  log body") do |project|
      project.tool("log")
      result = project.run("all")
      result.code.should eq(143)
      result.error.should contain("Rutofile:4")
      result.error.should contain("SIGTERM")
      project.calls.should be_empty
    end
  end

  it "respects an explicit nonzero check exit even when it resembles a signal" do
    Project.open("run:\n  ? exit 143\n  echo ran") do |project|
      result = project.run("run")
      result.code.should eq(0)
      result.output.should eq("ran\n")
    end
  end

  {Signal::INT, Signal::TERM, Signal::HUP}.each do |signal|
    it "forwards SIG#{signal} to the active shell and stops even if its trap exits 0" do
      with_temp_dir do |dir|
        File.write(File.join(dir, "Rutofile"), <<-RUTO)
          run:
              trap 'echo stopped; exit 0' INT TERM HUP; echo ready; read -r line
              echo unexpected
          RUTO
        child = Process.new(Project::BINARY, ["run"], chdir: dir, input: :pipe, output: :pipe)
        begin
          child.output.read_timeout = 5.seconds
          child.output.gets.should eq("ready")
          child.signal(signal)
          child.output.gets_to_end.should eq("stopped\n")
        ensure
          child.input.close
          status = child.wait
        end
        status.exit_code.should eq(128 + signal.value)
      end
    end
  end

  {% if flag?(:darwin) || flag?(:linux) %}
    {
      "command" => "/bin/sh -c 'echo ready; read -r line; echo leaked > late' | /bin/cat",
      "check"   => "? /bin/sh -c 'echo ready; /bin/cat; :' | /bin/cat",
    }.each do |kind, line|
      it "stops the entire #{kind} pipeline when only Ruto receives SIGTERM" do
        Project.open("run:\n    #{line}\n    echo unexpected") do |project|
          child = Process.new(Project::BINARY, ["run"], chdir: project.dir, input: :pipe, output: :pipe, error: :pipe)
          begin
            child.output.read_timeout = 5.seconds
            child.error.read_timeout = 5.seconds
            child.output.gets.should eq("ready")
            child.signal(Signal::TERM)
            # Both pipes must close while stdin is still open. A process
            # forked just after "ready" can hold only stderr open.
            child.output.gets_to_end.should be_empty
            child.error.gets_to_end.should contain("SIGTERM")
          ensure
            child.input.close
            status = child.wait
          end
          status.exit_code.should eq(143)
          File.exists?(File.join(project.dir, "late")).should be_false
        end
      end
    end
  {% end %}

  it "does not leave a shell waiting for input when cancelled during startup" do
    with_temp_dir do |dir|
      File.write(File.join(dir, "Rutofile"), "run:\n  read -r line\n  echo unexpected")
      child = Process.new(Project::BINARY, ["run"], chdir: dir, input: :pipe, output: :pipe, error: :pipe)
      begin
        child.error.read_timeout = 5.seconds
        child.output.read_timeout = 5.seconds
        child.error.gets.should eq("ruto │ Running   run")
        child.signal(Signal::TERM)
        child.output.gets_to_end.should be_empty
      ensure
        child.input.close
        status = child.wait
      end
      status.exit_code.should eq(143)
    end
  end

  it "previews the exact order, including an undecided check, with zero calls" do
    Project.open(Project::EXAMPLE) do |project|
      %w[crystal shards docker].each { |tool| project.tool(tool) }
      result = project.run("--dry-run", "release")
      result.code.should eq(0)
      result.output.should contain("? shards check (unknown")
      result.output.should contain("$ shards install")
      result.output.should contain("$ ./scripts/release.sh")
      result.output.should contain("found ")
      result.output.lines.select(&.matches?(/^\d+\./)).map(&.split[1]).should eq(%w[deps build test release])
      result.error.should be_empty
      project.calls.should be_empty
    end
  end

  it "explains a rejected prerequisite and selects the same alternate as a real run" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("crystal")
      project.tool("docker")
      preview = project.run("--dry-run", "build")
      preview.code.should eq(0)
      preview.output.should contain("rejected build [crystal]")
      preview.output.should contain("deps [shards]")
      preview.output.should contain("1. build [docker]")
      preview.output.should_not contain("$ crystal build")
      project.calls.should be_empty
      project.run("build").code.should eq(0)
      project.calls.should eq(["docker compose run --rm build"])
    end
  end

  it "does not even execute shell builtins in dry runs" do
    Project.open("mark:\n  ? echo checked >> calls\n  echo ran >> calls") do |project|
      project.run("--dry-run", "mark").code.should eq(0)
      project.calls.should be_empty
    end
  end

  {
    "all: ready missing"                           => "undefined task 'missing'",
    "all: ready loop\nloop: all"                   => "all -> loop -> all",
    "all: ready all"                               => "all -> all",
    "all: ready\nbad [a] [b]:\n  log bad"          => "Rutofile:4: invalid task header",
    "all: ready\n  log body\n  ? log late"         => "Rutofile:5: a '?' check",
    "all: ready other\nother [none]:\n  log other" => "no runnable candidate",
  }.each do |tail, reason|
    it "fails before running any commands for #{reason}" do
      Project.open("ready:\n  log ready\n#{tail}") do |project|
        project.tool("log")
        result = project.run("all")
        result.code.should eq(2)
        result.error.should contain(reason)
        project.calls.should be_empty
        preview = project.run("--dry-run", "all")
        preview.code.should eq(2)
        preview.error.should eq(result.error)
        project.calls.should be_empty
      end
    end
  end

  it "suggests listing tasks when the target does not exist" do
    Project.open(Project::EXAMPLE) do |project|
      result = project.run("typo")
      result.code.should eq(2)
      result.error.should contain("undefined task 'typo'")
      result.error.should contain("list available tasks")
    end
  end
end
