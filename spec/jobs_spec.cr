require "./cli_helper"

# A test controls the barrier via stdin. Timeouts only catch deadlocks.
private def parallel_run(project, *targets, &)
  child = Process.new(Project::BINARY, ["-q", "-j", "2"] + targets.to_a,
    chdir: project.dir, input: :pipe, output: :pipe, error: :pipe)
  begin
    child.output.read_timeout = 5.seconds
    child.error.read_timeout = 5.seconds
    yield child
  ensure
    child.input.close
    status = child.wait
  end
  status.exit_code
end

describe "ruto --jobs" do
  it "holds two jobs at a barrier and leaves the third queued until a slot opens" do
    Project.open(<<-'RUTO') do |project|
      deps:
          echo once
      one: deps
          echo ready; read -r line && echo done > released
      two: deps
          echo ready; read -r line && echo done > released
      three: deps
          test -f released && echo ran
      all: one two three
          echo complete
      RUTO
      code = parallel_run(project, "all") do |child|
        child.output.gets.should eq("[deps] once")
        Array.new(2) { child.output.gets.not_nil! }.sort!.should eq(["[one] ready", "[two] ready"])
        child.input.print "\n\n"
        child.input.flush
        child.output.gets_to_end.should eq("[three] ran\n[all] complete\n")
      end
      code.should eq(0)
    end
  end

  it "starts a newly ready task while a sibling is still blocked" do
    Project.open(<<-'RUTO') do |project|
      deps:
          echo ready > prepared
      # @alias d
      shared: deps
          ? echo check; test -f prepared
          exit 12
      lint: d
          echo waiting; read -r line
      build: shared d
          echo build
      test: build
          echo tested
      check: lint test
          echo complete
      RUTO
      code = parallel_run(project, "check", "test") do |child|
        child.output.gets.should eq("[shared] check")
        Array.new(3) { child.output.gets.not_nil! }.sort!.should eq(["[build] build", "[lint] waiting", "[test] tested"])
        child.input.puts "release"
        child.input.flush
        child.output.gets_to_end.should eq("[check] complete\n")
      end
      code.should eq(0)
    end
  end

  it "stops scheduling on failure and waits for all commands of a running sibling" do
    Project.open(<<-'RUTO') do |project|
      sibling:
          echo ready; read -r line
          echo finished
      bad:
          exit 17
      queued:
          echo unexpected
      all: sibling bad queued
          echo unexpected
      RUTO
      code = parallel_run(project, "all") do |child|
        child.output.gets.should eq("[sibling] ready")
        child.error.gets.not_nil!.should contain("Failed    bad (exit 17)")
        child.input.puts "release"
        child.input.flush
        child.output.gets_to_end.should eq("[sibling] finished\n")
        child.error.gets_to_end.should contain("Rutofile:5")
      end
      code.should eq(17)
    end
  end

  {% if flag?(:linux) || flag?(:darwin) %}
    it "reports failure and forwards cancellation even while a descendant holds the pipes" do
      Project.open(<<-'RUTO') do |project|
        bad:
            exec 3<&0; (echo ready; read -r line <&3) & exit 17
        RUTO
        code = parallel_run(project, "bad") do |child|
          child.output.gets.should eq("[bad] ready")
          child.error.gets.not_nil!.should contain("Failed    bad (exit 17)")
          child.signal(Signal::TERM)
          child.output.gets_to_end.should be_empty
        end
        code.should eq(143)
      end
    end

    it "forwards interruption to every running check and command and reaps both" do
      Project.open(<<-'RUTO') do |project|
        a:
            ? trap 'echo stopped; exit 0' TERM; echo ready; read -r line
            echo unexpected
        b:
            trap 'echo stopped; exit 0' TERM; echo ready; read -r line
            echo unexpected
        later:
            echo unexpected
        RUTO
        code = parallel_run(project, "a", "b", "later") do |child|
          Array.new(2) { child.output.gets.not_nil! }.sort!.should eq(["[a] ready", "[b] ready"])
          child.signal(Signal::TERM)
          child.output.gets_to_end.lines.sort!.should eq(["[a] stopped", "[b] stopped"])
          child.error.gets_to_end.lines.count(&.includes?("SIGTERM")).should eq(2)
        end
        code.should eq(143)
      end
    end
  {% end %}

  it "preserves sequential order and raw output by default and with one job" do
    Project.open("a:\n  printf a\nb:\n  printf b\nc: a\n  printf c\nall: c b") do |project|
      [%w[-q all], %w[-q -j 1 all], %w[--jobs=1 -q all]].each do |args|
        result = project.run(args)
        result.code.should eq(0)
        result.output.should eq("acb")
        result.error.should be_empty
      end
    end
  end

  it "keeps arguments, output streams and profile outcomes attributable" do
    Project.open(<<-'RUTO') do |project|
      all: first(quick) second($@)
      first:
          ? echo "$1"; exit 0
          echo unexpected
      second:
          printf '%s\n' "$@"; printf warning >&2
      RUTO
      result = project.run("--jobs", "2", "-q", "--profile", "all", "--", "a b", "--jobs")
      result.code.should eq(0)
      result.output.lines.sort!.should eq(["[first] quick", "[second] --jobs", "[second] a b"])
      result.error.should contain("[second] warning\n")
      result.error.should match(/first .*skipped/)
      result.error.should_not contain("Running")
    end
  end

  it "drains both streams and bounds long lines without losing bytes" do
    Project.open(<<-'RUTO') do |project|
      long:
          printf '%70000s' x; printf '%70000s' y >&2
      other:
          ? echo checking; exit 1
          printf 'one\ntwo'
      RUTO
      result = project.run("-qj2", "long", "other")
      result.code.should eq(0)
      lines = result.output.lines
      lines.select(&.starts_with?("[other]")).should eq(["[other] checking", "[other] one", "[other] two"])
      [lines.select(&.starts_with?("[long]")), result.error.lines].each_with_index do |chunks, index|
        chunks.size.should eq(2)
        chunks.map(&.lchop("[long] ")).join.should eq(" " * 69999 + (index.zero? ? "x" : "y"))
      end
    end
  end

  it "validates all selected arguments and shell lines before starting a check" do
    Project.open(<<-'RUTO') do |project|
      start:
          ? log check
          log body
      a: start dep(one)
      b: dep(two)
      dep:
          log dep
      bad:
          ? true
          if true; then
      RUTO
      project.tool("log")
      project.run("-j2", "a", "b").error.should contain("conflicting arguments")
      project.run("-j2", "a", "bad").error.should contain("shell syntax check failed")
      project.run("-j2", "a", "missing").code.should eq(2)
      project.calls.should be_empty
    end
  end

  it "previews dependency constraints without executing a check or promising an order" do
    Project.open("a:\n  ? log check\n  log body\nb: a") do |project|
      project.tool("log")
      preview = project.run("-j", "2", "--dry-run", "b")
      preview.output.should contain("Up to 2 jobs")
      preview.output.should contain("dependencies available: a")
      preview.output.should_not match(/^1\./m)
      plan = JSON.parse(project.run("--jobs=2", "--dry-run", "--json", "b").output)
      plan["jobs"].as_i.should eq(2)
      plan["steps"][1]["dependencies"][0].as_s.should eq("a")
      plan["steps"][0]["check_status"].as_s.should eq("unknown")
      project.calls.should be_empty
    end
  end

  it "requires a positive limit and a compatible action in the CLI and completions" do
    Project.open("run:\n  log run") do |project|
      project.tool("log")
      [%w[-j], %w[--jobs= run], %w[-j 0 run], %w[--jobs -1 run], %w[-j 1.2 run],
       %w[-j 2147483648 run], %w[-j2 --jobs 3 run], %w[-j2 --list], %w[-j2]].each do |args|
        project.run(args).code.should eq(2), args.inspect
      end
      project.run("--complete", "--dry-run", "--jo").output.should eq("--jobs\n")
      project.run("--complete", "-qj2", "r").output.should eq("run\n")
      project.run("--complete", "--jobs=2", "--jo").output.should be_empty
      project.run("--complete", "-j", "0", "").output.should be_empty
      project.run("--complete", "-j", "2", "--lint").output.should be_empty
      project.run("--complete", "--graph", "--jo").output.should be_empty
      project.run("--graph", "-j2", "run").code.should eq(2)
      project.calls.should be_empty
    end
  end
end
