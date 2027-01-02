require "./cli_helper"

describe "project discovery and validation" do
  {% unless flag?(:win32) %}
    it "rejects non-UTF-8 input before printing a preview and preserves literal shell arguments" do
      Project.open("run:\n  printf '%s' \"$1\"") do |project|
        invalid = "arg\xFF"
        [
          ["--using", invalid, "run"], ["--dry-run", "--tools", "sh,#{invalid}", "run"],
          ["-f", invalid], [invalid, "--help"], ["--dry-run", "run", "--", invalid],
          ["--json", "--dry-run", "run", "--", invalid],
        ].each do |args|
          result = project.run(args)
          result.code.should eq(2)
          result.output.should be_empty
          result.error.should contain("UTF-8")
        end
        completion = project.run("--complete", "-f", invalid, "")
        completion.code.should eq(0)
        completion.output.should be_empty
        completion.error.should be_empty
        literal = project.run("run", "--", invalid)
        literal.code.should eq(0)
        literal.output.should eq(invalid)
      end
    end
  {% end %}

  it "finds the nearest extensionless Rutofile in any case and preserves its spelling" do
    Project.open("parent:\n    echo parent") do |project|
      nested = File.join(project.path, "nested")
      Dir.mkdir(nested)
      %w[rutofile RUTOFILE rUtOfIle].each do |name|
        file = File.join(project.path, name)
        File.write(file, "run:\n  echo local\n")
        project.run(cwd: nested).output.should eq("run\n")
        project.run("--show", "run", cwd: nested).output.should contain("/#{name}:1")
        project.run("--complete", "ru", cwd: nested).output.should eq("run\n")
        project.run("run", cwd: nested).output.should eq("local\n")
        result = project.run("--init", cwd: project.path)
        result.code.should eq(2)
        result.error.should contain("#{name} already exists")
        project.run("--fmt", cwd: nested).code.should eq(0)
        File.read(file).should eq("run:\n    echo local\n")
        Dir.children(project.path).sort.should eq([name, "nested"].sort)
        File.delete(file)
      end
    end
  end

  it "ignores extensions and hidden names during discovery but accepts explicit DSL paths" do
    Project.open("parent:\n    :") do |project|
      %w[rutofile.yml Rutofile.yaml Rutofile.ruto .rutofile rutofile.old].each do |name|
        File.write(File.join(project.path, name), "local:\n    :")
      end
      project.run(cwd: project.path).output.should eq("parent\n")
      project.run("-f", "rutofile.yml", cwd: project.path).output.should eq("local\n")
      project.run("--init", cwd: project.path).code.should eq(0)
      Dir.children(project.path).should contain("Rutofile")
    end
  end

  it "requires an explicit choice between alternate spellings unless Rutofile exists" do
    Project.open("run:\n    echo parent") do |project|
      dir = project.path
      File.write(File.join(dir, "rutofile"), "run:\n    echo lower")
      # Only case-sensitive volumes can hold more than one spelling.
      unless File.exists?(File.join(dir, "RUTOFILE"))
        File.write(File.join(dir, "RUTOFILE"), "run:\n    echo upper")
        result = project.run("run", cwd: dir)
        result.code.should eq(2)
        result.error.should contain("RUTOFILE, rutofile")
        result.error.should contain("-f FILE")
        result.output.should be_empty
        project.run("--init", cwd: dir).code.should eq(2)
        project.run("-f", "RUTOFILE", "run", cwd: dir).output.should eq("upper\n")
        project.run("-f", "Rutofile", "run", cwd: dir).code.should eq(2)
        File.write(File.join(dir, "Rutofile"), "run:\n    echo canonical")
        project.run("run", cwd: dir).output.should eq("canonical\n")
      end
      project.run("-f", "rutofile", "run", cwd: dir).output.should eq("lower\n")
    end
  end

  it "does not skip a differently cased directory or broken link to run a parent task" do
    Project.open("run:\n    echo parent") do |project|
      path = File.join(project.path, "rUtoFile")
      Dir.mkdir(path)
      result = project.run("run", cwd: project.path)
      result.code.should eq(2)
      result.error.should contain("rUtoFile must be a regular file")
      Dir.delete(path)
      File.symlink("missing", path)
      result = project.run("run", cwd: project.path)
      result.code.should eq(2)
      result.error.should contain("rUtoFile not found")
      result.output.should be_empty
    end
  end

  it "refuses conflicting selectors instead of silently executing the last choice" do
    Project.open("run [a]:\n  a\nrun [b]:\n  b") do |project|
      %w[a b].each { |name| project.tool(name) }
      File.write(File.join(project.dir, "Other"), "run:\n  b")
      project.run("--using", "a", "--using=b", "run").code.should eq(2)
      project.run("-f", "Rutofile", "--file=Other", "run").code.should eq(2)
      project.run("--using", "a,b", "run").error.should contain("one executable")
      project.calls.should be_empty
    end
  end

  it "resolves relative PATH entries and commands from the closest project directory" do
    Project.open("build [tool]:\n  tool root") do |project|
      project.tool("tool")
      sub = File.join(project.dir, "src")
      inner = File.join(sub, "nested")
      Dir.mkdir_p(inner)
      result = project.run("build", cwd: inner, path: "tools")
      result.code.should eq(0)
      project.calls.should eq(["tool root"])
      File.write(File.join(sub, "Rutofile"), "local:\n  echo nested > output")
      project.run(cwd: inner).output.should eq("local\n")
      project.run("local", cwd: inner).code.should eq(0)
      File.read(File.join(sub, "output")).should eq("nested\n")
    end
  end

  it "keeps the invocation directory for checks and bodies run from the project root" do
    Project.open(<<-'RUTO') do |project|
      copy: setup
        ? test -f "$RUTO_INVOCATION_DIR/$1.done"
        read -r line < "$RUTO_INVOCATION_DIR/$1" && printf '%s\n' "$line" > collected
        log "$RUTO_INVOCATION_DIR" "$1"
      setup:
        log "$RUTO_INVOCATION_DIR"
      RUTO
      project.tool("log")
      sub = File.join(project.dir, "notes & files")
      Dir.mkdir(sub)
      file = "new note.txt"
      File.write(File.join(sub, file), "copied\n")
      dir = File.realpath(sub)
      root = File.realpath(project.dir)
      preview = project.run("--dry-run", "copy", "--", file, cwd: sub)
      preview.output.should contain("Working directory: #{root}")
      project.calls.should be_empty
      result = project.run("--verbose", "copy", "--", file, cwd: sub)
      result.code.should eq(0)
      result.error.should contain("Working directory: #{root}")
      File.read(File.join(project.dir, "collected")).should eq("copied\n")
      project.calls.should eq(["log #{dir}", "log #{dir} #{file}"])
      File.touch(File.join(sub, "#{file}.done"))
      result = project.run("-f", "../Rutofile", "copy", "--", file, cwd: sub)
      result.code.should eq(0)
      result.error.should contain("ruto │ Skipped   copy")
      project.calls.size.should eq(3)
      project.run("--dry-run", "copy").output.should_not contain("Working directory:")
      json = project.run("--json", "--dry-run", "copy", "--", file, cwd: sub)
      JSON.parse(json.output)["steps"].as_a.last["arguments"][0].as_s.should eq(file)
    end
  end

  it "uses the caller's directory with a custom file and leaves literal arguments alone" do
    Project.open do |project|
      File.write(File.join(project.path, "Custom"), "where:\n  echo \"$RUTO_INVOCATION_DIR\"\n  echo \"$1\"")
      result = project.run("-f", "tools/Custom", "--quiet", "where", "--", "../a b")
      result.code.should eq(0)
      result.error.should be_empty
      result.output.lines.should eq([File.realpath(project.dir), "../a b"])
    end
  end

  it "uses an explicit file relative to the caller and never falls back to discovery" do
    Project.open("default:\n  echo wrong") do |project|
      sub = File.join(project.dir, "other dir")
      Dir.mkdir(sub)
      file = File.join(sub, "my tasks")
      File.write(file, "custom:\n  echo yep > output")
      project.run("-f", "other dir/my tasks", "custom").code.should eq(0)
      File.read(File.join(sub, "output")).should eq("yep\n")
      project.run("--file", file, "--list").output.should eq("custom\n")
      project.run("--file=#{file}", "--show", "custom").output.should contain("#{file}:1")
      project.run("-f", "--dry-run", "default").error.should contain("missing file name")
      project.run("--using", "--dry-run", "default").error.should contain("missing tool name")
      missing = project.run("-f", "missing", "default")
      missing.code.should eq(2)
      missing.error.should contain("missing not found")
      missing.output.should be_empty
    end
  end

  it "keeps the selected file in follow-up commands, including shell quoting" do
    Project.open do |project|
      name = "Project's tasks"
      File.write(File.join(project.dir, name), "build [cc]:\n  cc")
      command = Process.quote(["ruto", "-f", name])
      project.run("-f", name, "typo").error.should contain(command)
      project.run("-f", name, "--using", "other", "build").error.should contain("#{command} --show build")
      project.run("-f", name, "--doctor").output.should contain("#{command} --show TASK")
      project.tool("cc")
      project.run("-f", name, "--doctor", "build").output.should contain("#{command} --using cc build")
      project.calls.should be_empty
    end
  end

  it "stops discovery at a broken link instead of silently using the parent project" do
    Project.open("run:\n  echo wrong") do |project|
      File.symlink("missing", File.join(project.path, "Rutofile"))
      result = project.run("run", cwd: project.path)
      result.code.should eq(2)
      result.error.should contain("Rutofile not found")
      result.error.should_not contain("--init")
      result.output.should be_empty
    end
  end

  it "lists unique task names with their first available documentation" do
    source = <<-RUTO
      # Format the code.
      fmt:
        echo fmt
      build [cc]:
        cc
      test:
        echo test
      # Build
      # the project.
      build [docker]:
        docker
      RUTO
    Project.open(source) do |project|
      result = project.run
      result.code.should eq(0)
      result.output.lines.should eq(["fmt    Format the code.", "build  Build the project.", "test"])
      project.run("--list").output.should eq(result.output)
      project.run("-l").output.should eq(result.output)
    end
  end

  it "keeps descriptions readable when one task has a very long name" do
    long = "x" * 512
    Project.open("# One\na:\n  :\n# Two\nbuild:\n  :\n# Long\n#{long}:\n  :") do |project|
      project.run.output.lines.should eq(["a      One", "build  Two", "#{long}  Long"])
    end
  end

  it "reports hidden graph problems together without evaluating checks" do
    source = <<-RUTO
      ok:
        ? log check
        log body
      alt [absent]: typo
      loop [absent]: loop
      more: ok ok
      RUTO
    Project.open(source) do |project|
      project.tool("log")
      result = project.run("--lint")
      result.code.should eq(2)
      result.error.should contain("Rutofile:4: undefined task 'typo'")
      result.error.should contain("loop -> loop")
      result.error.should contain("duplicate dependency 'ok'")
      project.tool("absent")
      project.run("--lint").error.should eq(result.error)
      project.calls.should be_empty
      project.run("ok").code.should eq(0)
      project.calls.should eq(["log check"])
    end
  end

  it "accepts valid alternatives with an empty tool directory" do
    Project.open(Project::EXAMPLE) do |project|
      result = project.run("--lint")
      result.code.should eq(0)
      result.output.should contain("No issues")
    end
  end

  ["  build:", "  test [tool]: build # comment", "    log deeper"].each do |line|
    it "rejects a misplaced #{line.inspect} before any shell can start" do
      Project.open("run:\n  log before\n#{line}\n  log after") do |project|
        project.tool("log")
        result = project.run("run")
        result.code.should eq(2)
        result.error.should contain("Rutofile:3:")
        result.error.should contain("indentation")
        project.run("--lint").error.should eq(result.error)
        project.calls.should be_empty
      end
    end
  end

  it "hints at the separator only for an unknown target after a valid task" do
    Project.open("# @alias v\nversion:\n  log version \"$@\"\nother:\n  log other\nbad: missing") do |project|
      project.tool("log")
      [%w[version 1.2.3], %w[--dry-run v 1.2.3], %w[--dry-run --json other v 1.2.3]].each do |args|
        result = project.run(args + ["sensitive"])
        result.code.should eq(2)
        result.output.should be_empty
        result.error.should contain("undefined task '1.2.3'")
        result.error.should contain("ruto TASK -- ARGS")
        result.error.should_not contain("sensitive")
      end
      project.run("version", "othr").error.should contain("Did you mean 'other'?")
      project.run("unknown", "version").error.should_not contain("ruto TASK -- ARGS")
      project.run("version", "bad").error.should_not contain("ruto TASK -- ARGS")
      project.calls.should be_empty
      project.run("other", "v", "--", "1.2.3").code.should eq(0)
      project.calls.should eq(["log other", "log version 1.2.3"])
    end
  end

  it "suggests close matches for misspelled tasks, options, and tools" do
    Project.open(Project::EXAMPLE) do |project|
      project.run("buid").error.should eq(<<-ERROR + "\n")
        ruto │ Error     undefined task 'buid'

               Did you mean 'build'?

               To list available tasks, run
                 ruto
        ERROR
      project.run("--show", "buid").error.should contain("Did you mean 'build'?")
      project.run("--usng", "docker", "build").error.should contain("Did you mean '--using'?")
      project.run("--using", "doker", "build").error.should contain("Did you mean 'docker'?")
      project.run("unrelated").error.should_not contain("Did you mean")
    end
  end
end

describe "candidate inspection and selection" do
  it "shows all implementations, their checks, and the automatic choice without running anything" do
    source = <<-RUTO
      # Check for an artifact.
      build [local]: deps
        ? log check
        log build
      build [docker]:
        log docker
      build:
        log fallback
      deps [shards]:
        log prepare
      RUTO
    Project.open(source) do |project|
      %w[local docker log].each { |tool| project.tool(tool) }
      result = project.run("--show", "build")
      result.code.should eq(0)
      result.output.should start_with("ruto │ Routes    build\n")
      result.output.should contain("1. build [local] (Rutofile:2)")
      result.output.should contain("Check for an artifact.")
      result.output.should contain("Requires: deps")
      result.output.should contain("'shards' missing")
      result.output.should contain("? log check (unknown)")
      result.output.should contain("2. build [docker] (Rutofile:5)\n   Status: available (selected)")
      result.output.should contain("3. build (Rutofile:7)\n   Status: available\n")
      result.output.should contain("$ log fallback")
      project.tool("shards")
      ready = project.run("--show", "build")
      ready.output.should contain("Requires: deps\n   Status: available (selected)")
      ready.output.lines.count(&.includes?("(selected)")).should eq(1)
      project.calls.should be_empty
    end
  end

  it "explains a shared blocker once while identifying every affected candidate" do
    Project.open(<<-RUTO) do |project|
      run [cc]: deps
      run [ld]: deps extra
      run [missing]:
        log blocked
      run:
        log fallback
      deps: setup
      setup [make]:
        log setup
      extra [zip]:
        log extra
      RUTO
      %w[cc ld log].each { |tool| project.tool(tool) }
      %w[--show --doctor].each do |mode|
        result = project.run(mode, "run")
        result.code.should eq(0)
        result.output.lines.count(&.includes?("Status: unavailable")).should eq(3)
        result.output.lines.count(&.includes?("'make' missing")).should eq(1)
        result.output.should contain("Reason: requires deps")
        result.output.should contain("Reason: setup [make] (Rutofile:8)")
        result.output.should_not contain("Reason: run [")
        result.output.should contain("requires deps, extra")
        result.output.should contain("'zip' missing")
        result.output.should contain("'missing' missing")
        result.output.should contain("4. run (Rutofile:5)\n   Status: available (selected)")
      end
      project.calls.should be_empty
    end
  end

  it "reports executable paths, missing tools and readiness through prerequisites" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("crystal")
      project.tool("docker")
      result = project.run("--doctor")
      result.code.should eq(0)
      result.output.should start_with("ruto │ Doctor\n\nTools\n")
      result.output.should contain("\nTasks\n")
      result.output.should contain("crystal  available (#{project.path}/crystal)")
      result.output.should contain("shards   missing")
      result.output.should contain("build    available via docker")
      result.output.should contain("deps     unavailable - missing tool 'shards'")
      result.output.should contain("test     unavailable - blocked by 'deps'")
      result.output.should contain("release  unavailable - blocked by 'test'")
      project.tool("shards")
      ready = project.run("--doctor")
      ready.output.should contain("build    available via crystal")
      ready.output.should contain("release  available")
      project.calls.should be_empty
    end
  end

  it "summarizes blocked alternatives without expanding the whole tree in --doctor" do
    Project.open(<<-RUTO) do |project|
      build [file:Makefile]:
          make
      build [docker]:
          docker build
      build [cc]:
          cc
      RUTO
      project.tool("docker")
      result = project.run("--doctor", "--without", "docker")
      result.code.should eq(0)
      result.output.should contain("docker  excluded by --without\n")
      result.output.should contain("cc      missing\n")
      result.output.should contain("build  unavailable - missing file 'Makefile' / 'docker' excluded by --without (+1 more)")
      result.output.should contain("ruto --without docker --show TASK")
      project.calls.should be_empty
    end
  end

  it "distinguishes a missing tool from an invalid definition during inspection" do
    Project.open("absent [no]:\n  log no\nbad: missing\nloop: loop") do |project|
      project.run("--show", "absent").code.should eq(0)
      project.run("--show", "bad").code.should eq(2)
      result = project.run("--doctor")
      result.code.should eq(2)
      result.output.should contain("absent  unavailable")
      result.output.should contain("bad     invalid")
      result.output.should contain("undefined task 'missing'")
      result.output.should contain("loop -> loop")
    end
  end

  it "pins Docker in both planning and execution even when local tools are available" do
    Project.open(Project::EXAMPLE) do |project|
      %w[crystal docker shards].each { |tool| project.tool(tool) }
      result = project.run("--dry-run", "--using", "docker", "build")
      result.code.should eq(0)
      result.output.should contain("forced by --using docker")
      result.output.should_not contain("shards")
      project.calls.should be_empty
      project.run("--using", "docker", "build").code.should eq(0)
      project.calls.should eq(["docker compose run --rm build"])
    end
  end

  it "offers a safe unpinned preview in the same project and simulation" do
    Project.open do |project|
      name = "Team tasks"
      File.write(File.join(project.dir, name), Project::EXAMPLE)
      project.tool("docker")
      result = project.run("-f", name, "--dry-run", "--without", "crystal", "--using", "crystal", "build")
      result.code.should eq(2)
      args = ["-f", name, "--without", "crystal", "--dry-run", "build"]
      result.error.should contain(Process.quote(["ruto"] + args))
      project.run(args).output.should contain("build [docker]")
      project.calls.should be_empty
    end
  end

  it "refuses a missing, unmatched, or incomplete forced route without retrying" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("docker")
      project.run("--using", "crystal", "build").error.should contain("'crystal' missing")
      project.tool("crystal")
      result = project.run("--using", "crystal", "build")
      result.code.should eq(2)
      result.error.should contain("'shards' missing")
      result.error.should_not contain("docker")
      project.run("--using", "docker", "build", "test").error.should contain("no [docker] candidate for 'test'")
      project.calls.should be_empty
    end
  end

  it "keeps all targets when a pinned prerequisite blocks another requested task" do
    Project.open(<<-RUTO) do |project|
      release [cc]: build
          cc release
      build [cc]: prepare
          cc build
      build [docker]:
          docker build
      prepare [cmake]:
          cmake
      RUTO
      result = project.run("--dry-run", "--tools", "cc,docker", "--using", "cc", "release", "build", "--", "private-arg")
      result.code.should eq(2)
      result.error.should contain("requires prepare")
      preview = %w[--tools cc,docker --dry-run release build]
      result.error.should contain(Process.quote(["ruto"] + preview))
      result.error.should_not contain("private-arg")
      project.run(preview).output.should contain("build [docker]")
      project.calls.should be_empty
    end
  end

  it "selects among matching candidates in order while allowing normal dependency selection" do
    source = <<-RUTO
      build [tool]: blocked
        log wrong
      build [tool]: deps
        log chosen
      build [tool]:
        log later
      blocked [absent]:
        log never
      deps [other]:
        log deps
      RUTO
    Project.open(source) do |project|
      %w[log tool other].each { |tool| project.tool(tool) }
      project.run("--using", "tool", "build").code.should eq(0)
      project.calls.should eq(["log deps", "log chosen"])
    end
  end

  it "pins all requested targets before visiting one as a dependency of another" do
    source = "all [tool]: prep\nprep:\n  log auto\nprep [tool]:\n  log pinned"
    Project.open(source) do |project|
      %w[log tool].each { |tool| project.tool(tool) }
      project.run("--using", "tool", "all", "prep").code.should eq(0)
      project.calls.should eq(["log pinned"])
    end
  end
end

describe "multi-task plans" do
  it "previews and runs ordered targets with shared dependencies and repeated names once" do
    source = <<-RUTO
      prepare:
        log prepare
      fmt:
        log fmt
      test: prepare
        log test
      build: prepare test
        log build
      RUTO
    Project.open(source) do |project|
      project.tool("log")
      preview = project.run("--dry-run", "fmt", "test", "build", "fmt", "prepare")
      preview.code.should eq(0)
      preview.output.lines.select(&.includes?("$ log")).should eq(
        ["   $ log fmt", "   $ log prepare", "   $ log test", "   $ log build"])
      project.calls.should be_empty
      project.run("fmt", "test", "build", "fmt", "prepare").code.should eq(0)
      project.calls.should eq(["log fmt", "log prepare", "log test", "log build"])
    end
  end

  it "starts nothing when a later target is unknown, cyclic, or unavailable" do
    Project.open("first:\n  ? log check\n  log run\ncycle: cycle\nblocked [absent]:\n  log blocked") do |project|
      project.tool("log")
      %w[missing cycle blocked].each do |name|
        result = project.run("first", name)
        result.code.should eq(2)
        result.error.should contain(name)
        project.run("--dry-run", "first", name).error.should eq(result.error)
      end
      project.calls.should be_empty
    end
  end

  it "preserves the first failing exit code and cancels later targets" do
    Project.open("first:\n  stop\nlater:\n  log later") do |project|
      project.tool("stop", "exit 17")
      project.tool("log")
      project.run("first", "later").code.should eq(17)
      project.calls.should eq(["stop"])
    end
  end

  it "passes literal arguments only to the last named task's check and every body line" do
    source = <<-'RUTO'
      first:
        echo first=$#
      deps:
        echo deps=$#
      test: deps
        ? echo check=$# "$1" && exit 1
        printf '<%s>\n' "$@"
        echo body=$#
      RUTO
    Project.open(source) do |project|
      args = {"first", "test", "--", "--help", "two words", "", "a'b", "$(echo bad >ran)", "; exit 17", "--", "*"}
      preview = project.run("--dry-run", *args)
      preview.code.should eq(0)
      preview.output.lines.count(&.includes?("arguments:")).should eq(1)
      preview.output.should contain("two words")
      result = project.run(*args)
      result.code.should eq(0)
      result.output.lines.should eq(["first=0", "deps=0", "check=8 --help", "<--help>", "<two words>",
                                     "<>", "<a'b>", "<$(echo bad >ran)>", "<; exit 17>", "<-->", "<*>", "body=8"])
      File.exists?(File.join(project.dir, "ran")).should be_false
    end
  end

  it "passes arguments to the last target even when already needed as a dependency" do
    Project.open("all: test\ntest:\n  ? test \"$1\" = skip\n  echo ran") do |project|
      result = project.run("all", "test", "--", "skip")
      result.code.should eq(0)
      result.output.should be_empty
      result.error.should contain("ruto │ Skipped   test")
    end
  end
end
