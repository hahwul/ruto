require "./cli_helper"

describe "project discovery and validation" do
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

  it "stops discovery at a broken link instead of silently using the parent project" do
    Project.open("run:\n  echo wrong") do |project|
      File.symlink("missing", File.join(project.path, "Rutofile"))
      result = project.run("run", cwd: project.path)
      result.code.should eq(2)
      result.error.should contain("Rutofile not found")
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

  it "suggests close matches for misspelled tasks, options, and tools" do
    Project.open(Project::EXAMPLE) do |project|
      project.run("buid").error.should contain("Did you mean 'build'?")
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

  it "reports executable paths, missing tools and readiness through prerequisites" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("crystal")
      project.tool("docker")
      result = project.run("--doctor")
      result.code.should eq(0)
      result.output.should contain("crystal  available (#{project.path}/crystal)")
      result.output.should contain("shards  missing")
      result.output.should contain("build  available via docker")
      result.output.should contain("release  unavailable")
      project.tool("shards")
      ready = project.run("--doctor")
      ready.output.should contain("build  available via crystal")
      ready.output.should contain("release  available")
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
      result.output.should contain("bad  invalid")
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
      result.error.should contain("skipping test")
    end
  end
end
