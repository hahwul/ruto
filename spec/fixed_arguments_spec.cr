require "./cli_helper"

describe "Fixed dependency arguments" do
  it "plans and runs the selected route without a nested CLI call" do
    Project.open(<<-'RUTO') do |project|
      quick :c(quick)
      # @alias c
      check [cc]:
          log native
      # @args 1
      # @arg 1 quick|full
      check:
          ? ready "$@"
          printf 'mode=%s\n' "$1"
      RUTO
      project.tool("ready", "exit 1")
      project.run("--fmt").code.should eq(0)
      File.read_lines(File.join(project.dir, "Rutofile")).first.should eq("quick: c(quick)")
      project.run("--fmt", "--check").code.should eq(0)
      project.run("--lint").code.should eq(0)
      project.run("--show", "quick").output.should contain("check(quick)")
      project.run("--why", "quick").output.should contain("check(quick)")
      project.run("--tree", "quick").output.should contain("check")
      project.run("--dry-run", "quick").output.should contain("arguments: quick")
      steps = JSON.parse(project.run("--dry-run", "--json", "quick").output)["steps"].as_a
      steps.map(&.["name"].as_s).should eq(%w[check quick])
      steps[0]["arguments"].as_a.map(&.as_s).should eq(["quick"])
      steps[1]["arguments"].as_a.should be_empty
      steps[1]["dependencies"][0].as_s.should eq("check")
      steps[1]["dependency_arguments"][0][0].as_s.should eq("quick")
      steps[1]["forwarded_dependencies"]?.should be_nil
      project.calls.should be_empty
      project.run("quick", "--", "other").output.should eq("mode=quick\n")
      project.calls.should eq(["ready quick"])
    end
  end

  it "splices arguments between literals through multiple levels without interpreting them" do
    Project.open(<<-'RUTO') do |project|
      top: clean middle(--mode=fast,$@,end)
      clean:
          log clean "$#"
      middle: show(src/a.b,$@,v1:+)
      show:
          printf '<%s>\n' "$@"
      RUTO
      project.tool("log")
      entry = JSON.parse(project.run("--list", "--json").output)[0]["candidates"][0]
      entry["forwarded_dependencies"][0].as_s.should eq("middle")
      entry["dependency_arguments"][0].as_nil
      entry["dependency_arguments"][1].as_a.map(&.as_s).should eq(["--mode=fast", "$@", "end"])
      [[] of String, ["a b", "", "$(echo hi)", "$@"]].each do |args|
        expected = ["src/a.b", "--mode=fast"] + args + ["end", "v1:+"]
        result = project.run(%w[top --] + args)
        result.code.should eq(0)
        result.output.lines.should eq(expected.map { |arg| "<#{arg}>" })
      end
      project.calls.should eq(["log clean 0", "log clean 0"])
    end
  end

  it "deduplicates equal vectors and rejects conflicting paths before any check" do
    Project.open(<<-'RUTO') do |project|
      run: start fixed forward($@)
      start:
          ? log check
          log start
      fixed: dep(quick)
      forward: dep($@)
      other: dep(full)
      bare: dep
      # @arg 1 quick|full
      dep:
          log "$@"
      RUTO
      project.tool("log")
      project.run("--complete", "run", "--", "").output.lines.should eq(["quick"])
      project.run("--complete", "other", "run", "--", "").output.should be_empty
      [%w[run], %w[run -- full], %w[fixed other], %w[bare fixed], %w[fixed dep], %w[dep fixed]].each do |args|
        result = project.run(args)
        result.code.should eq(2)
        result.error.should contain("conflicting arguments for shared task 'dep'")
      end
      project.calls.should be_empty
      project.run("run", "--", "quick").code.should eq(0)
      project.calls.should eq(["log check", "log quick"])
      project.run("fixed", "dep", "--", "quick").code.should eq(0)
      project.calls.last.should eq("log quick")
    end
  end

  it "validates fixed values and counts only on winning paths before execution" do
    Project.open(<<-'RUTO') do |project|
      bad: first dep(bad)
      many: first dep(quick,$@)
      good: dep(wrong) blocked
      good: dep(quick)
      blocked [cc]:
          :
      first:
          ? log check
          log first
      # @arg 1 quick|full
      # @args 1
      dep:
          log "$@"
      RUTO
      project.tool("log")
      project.run("bad").error.should contain("argument 1 must match quick|full")
      project.run("many", "--", "x").error.should contain("expected 1 argument, got 2")
      result = project.run("--dry-run", "--json", "bad")
      result.code.should eq(2)
      result.output.should be_empty
      project.calls.should be_empty
      project.run("good").code.should eq(0)
      project.calls.should eq(["log quick"])
    end
  end

  it "completes shifted choices and accounts for fixed suffixes" do
    Project.open(<<-'RUTO') do |project|
      # @arg 1 red|green
      run: middle(quick,$@)
      middle: check($@,--quiet)
      fixed: check(quick,blue,--quiet)
      # @args 3
      # @arg 1 quick|full
      # @arg 2 blue|green
      # @arg 3 --quiet|--verbose
      check:
          :
      RUTO
      project.run("--complete", "run", "--", "").output.lines.should eq(["green"])
      project.run("--complete", "run", "--", "green", "").output.should be_empty
      project.run("--complete", "fixed", "--", "").output.should be_empty
    end
  end

  it "rejects empty fields, repeated forwarding and shell expressions" do
    ["", ",", "one,", ",one", "one,,two", "one, two", "$@,$@", "$1", "$HOME", "$(date)", "'two'", "a;b", "a)(b"].each do |value|
      expect_raises(Ruto::Error, "invalid dependency") do
        Ruto::Parser.parse("go: dep(#{value})")
      end
    end
  end
end
