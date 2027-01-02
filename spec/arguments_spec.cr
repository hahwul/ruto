require "./cli_helper"

describe "Task argument validation" do
  it "checks the whole plan before earlier targets, prerequisites or checks run" do
    Project.open(<<-'RUTO') do |project|
      earlier:
          log earlier
      prepare:
          ? log check
          log prepare
      # @alias r
      # @args 1..2
      # @arg 1 debug|release
      # @arg 2 /[0-9]+/
      report: prepare
          ? log report-check
          log report "$@"
      RUTO
      project.tool("log", "exit 0")
      [([] of String), %w[debug 1 extra], %w[other], %w[debug -1], %w[debug 1x], ["release", ""]].each do |args|
        [([] of String), %w[--dry-run], %w[--dry-run --json]].each do |flags|
          result = project.run(flags + %w[earlier r --] + args)
          result.code.should eq(2)
          result.output.should be_empty
          result.error.should contain("Rutofile:10: 'report'")
          result.error.should contain("Usage: ruto report -- ARGS (count 1..2, $1 debug|release, $2 /[0-9]+/)")
        end
      end
      project.calls.should be_empty
      project.run("r", "--", "debug").code.should eq(0)
      project.run("report", "--", "release", "0").code.should eq(0)
      project.calls.should eq(["log check", "log report-check"] * 2)
    end
  end

  it "reports usage during inspection and offers literal choices for the selected route" do
    Project.open(<<-'RUTO') do |project|
      # @args 1
      # @arg 1 fast|slow
      test [cc]:
          :
      # @alias t
      # Run tests.
      # @arg 2 short|long
      # @args 1..
      test:
          :
      RUTO
      project.run("--why", "t").code.should eq(0)
      project.run("--tree", "t").code.should eq(0)
      project.run("--show", "t").output.should contain("Usage: ruto test -- ARGS (count 1, $1 fast|slow)")
      project.run("--doctor", "test").output.should contain("$2 short|long")
      project.run("--dry-run", "t", "--", "x").output.should contain("Usage: ruto test -- ARGS")
      plan = JSON.parse(project.run("--dry-run", "--json", "t", "--", "", "long", "extra").output)
      spec = plan["steps"][0]["argument_spec"]
      spec["min"].as_i.should eq(1)
      spec["max"].raw.should be_nil
      spec["constraints"]["2"].as_s.should eq("short|long")
      spec["usage"].as_s.should contain("$2 short|long")
      project.run("--complete", "t", "--", "x", "s").output.should eq("short\n")
      project.run("--complete-docs", "--dry-run", "--tools", "cc", "t", "--", "").output.lines.should eq(%w[fast slow])
      project.run("--complete", "test", "--", "").output.should be_empty
      project.run("--list").output.lines.should eq([
        "test (t)  Run tests.",
        "          [cc] $1  <fast | slow>",
        "          [unconditional] $2  [short | long]",
      ])
      project.tool("cc")
      project.run("test", "--", "fast", "long").code.should eq(2)
      project.run("test", "--", "slow").code.should eq(0)
    end
  end

  it "lists literal choices in position order under the description without changing JSON" do
    Project.open(<<-'RUTO') do |project|
      # @group Build
      # @alias b
      # Compile the app.
      # @args 1..3
      # @arg 3 macos|linux|macos
      # @arg 2 /[0-9]+/
      # @arg 1 debug|release
      build [cc]:
          :
      # @group Build
      # @args 1
      # @arg 1 /a|b/
      run:
          :
      # @arg 1 hidden|secret
      # @private
      helper:
          :
      RUTO
      expected = [
        "[Build]",
        "  build (b)  Compile the app.",
        "             $1  <debug | release>",
        "             $3  [macos | linux]",
        "  run",
      ]
      project.run.output.lines.should eq(expected)
      project.run("-l").output.lines.should eq(expected)
      project.run("--group", "Build").output.lines.should eq(expected)
      entry = JSON.parse(project.run("--list", "--json").output)[0]
      entry["description"].as_s.should eq("Compile the app.")
      entry["candidates"][0]["argument_spec"]["constraints"]["3"].as_s.should eq("macos|linux|macos")
    end
  end

  it "shows shared choices once and labels choices missing from another route" do
    Project.open(<<-'RUTO') do |project|
      # @arg 1 fast|slow
      test [cc]:
          :
      # @arg 1 fast|slow
      test:
          :
      run [cc]:
          :
      # @arg 1 local|ci
      run [docker]:
          :
      # @args 1
      free:
          :
      RUTO
      project.run("--list").output.lines.should eq([
        "test",
        "      $1  [fast | slow]",
        "run",
        "      [docker] $1  [local | ci]",
        "free",
      ])
    end
  end

  it "distinguishes routes that require the same choices at different positions" do
    Project.open(<<-'RUTO') do |project|
      # Generate a report.
      # @args 1..2
      # @arg 1 debug|release
      # @arg 2 json|text
      report [cc]:
          :
      # @args 2
      # @arg 2 json|text
      # @arg 1 debug|release
      report [docker]:
          :
      RUTO
      project.run("--list").output.lines.should eq([
        "report  Generate a report.",
        "        [cc] $1  <debug | release>",
        "        [cc] $2  [json | text]",
        "        [docker] $1  <debug | release>",
        "        [docker] $2  <json | text>",
      ])
    end
  end

  it "validates forwarded and unforwarded dependencies on winning routes only" do
    Project.open(<<-'RUTO') do |project|
      build: ignored unavailable
      build: prep($@)
      other: prep
      unavailable [cc]:
          :
      # @args 1
      ignored:
          :
      # @private
      # @arg 1 /a|bb/
      # @args 1
      prep:
          log "$@"
      RUTO
      project.tool("log")
      project.run("build", "--", "ab").error.should contain("argument 1 must match /a|bb/")
      project.run("other", "--", "a").error.should contain("'prep' expected 1 argument")
      project.calls.should be_empty
      project.run("build", "--", "bb").code.should eq(0)
      project.calls.should eq(["log bb"])
    end
  end

  it "compiles standalone patterns and enforces both boundaries without rewriting the pattern" do
    expect_raises(Ruto::Error, "Rutofile:1: invalid argument regular expression") do
      Ruto::Parser.parse("# @arg 1 /cat)|(dog/\nrun:\n  :")
    end
    Project.open("# @arg 1 /(?x) a | abc # mode/\nrun:\n  :") do |project|
      project.run("--lint").code.should eq(0)
      ["a", "abc"].each { |value| project.run("run", "--", value).code.should eq(0) }
      ["xa", "abcx", "a\n"].each { |value| project.run("run", "--", value).code.should eq(2) }
    end
  end

  it "accepts zero arguments and leaves unannotated declarations unrestricted" do
    Project.open("# @args 0\nzero:\n    :\n# @args 1\n\nfree:\n    :\n") do |project|
      project.run("zero").code.should eq(0)
      project.run("zero", "--", "").code.should eq(2)
      project.run("free", "--", "a", "b").code.should eq(0)
      project.run("--fmt", "--check").code.should eq(0)
    end
  end

  it "rejects malformed, duplicate and impossible argument annotations during parsing" do
    ["args", "args -1", "args 2..1", "args 1..x", "args 9999999999999", "args 1\n# @args 2",
     "arg 0 x", "arg 1 /[/", "arg 1 /abc", "arg 1 a||b", "arg 1 a\n# @arg 1 b",
     "arg 2 a\n# @args 1", "args 0\n# @arg 1 a"].each do |entry|
      expect_raises(Ruto::Error, "Rutofile:") do
        Ruto::Parser.parse("# @#{entry}\ngo:\n    :", include_commands: false, include_docs: false)
      end
    end
  end
end

describe "Argument usage and completion" do
  it "retains file and route selection in argument diagnostics and JSON" do
    Project.open do |project|
      file = "Other tasks"
      File.write(File.join(project.dir, file), "# @args 1\nrun:\n  :\n# @args 2\nrun [cc]:\n  :")
      project.tool("cc")
      command = Process.quote(["ruto", "-f", file])
      plain = "Usage: #{command} run -- ARGS"
      pinned = "Usage: #{command} --using cc run -- ARGS"
      result = project.run("-f", file, "--using", "cc", "run", "--", "x")
      result.code.should eq(2)
      result.error.should contain(pinned)
      args = ["-f", file, "--dry-run", "--using", "cc", "run", "--", "x", "y"]
      project.run(args).output.should contain(pinned)
      plan = JSON.parse(project.run(["--json"] + args).output)
      plan["steps"][0]["argument_spec"]["usage"].as_s.should contain(pinned)
      list = JSON.parse(project.run("-f", file, "--list", "--json").output)
      list[0]["candidates"][0]["argument_spec"]["usage"].as_s.should contain(plain)
      report = JSON.parse(project.run("-f", file, "--doctor", "--json", "run").output)
      report["tasks"][0]["selected"]["argument_spec"]["usage"].as_s.should contain(plain)
    end
  end

  it "offers values compatible with all recipients, including private prerequisites" do
    Project.open(<<-'RUTO') do |project|
      # @alias r
      # @arg 1 red|blue|green
      # @arg 2 x|y
      run: wrapper($@) ordinary
      wrapper: check($@)
      # @private
      # @args 1
      # @arg 1 /red|blue/
      check:
          log check
      # @arg 1 blue|green
      second: run($@)
      # @args 0
      ordinary:
          log ordinary
      conflict: check run($@)
      RUTO
      project.tool("log")
      project.run("--complete", "r", "--", "").output.lines.should eq(%w[red blue])
      project.run("--complete", "r", "--", "red", "").output.should be_empty
      project.run("--complete-docs", "second", "--", "").output.lines.should eq(["blue"])
      project.run("--complete", "conflict", "--", "").output.should be_empty
      project.run("--complete", "--json", "r", "--", "").output.should be_empty
      project.run("--complete", "--dry-run", "--json", "r", "--", "b").output.lines.should eq(["blue"])
      project.calls.should be_empty
    end
  end
end
