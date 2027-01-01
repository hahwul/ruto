require "./cli_helper"

describe "task aliases" do
  it "suggests a misspelled alias for targets and dependencies without running it" do
    Project.open("release: deploy-pro\n# @alias deploy-prod\nship:\n  log ship") do |project|
      project.tool("log")
      [%w[deploy-pro], %w[--why deploy-pro], %w[release], %w[--lint]].each do |args|
        result = project.run(args)
        result.code.should eq(2)
        result.error.should contain("Did you mean 'deploy-prod'?")
      end
      project.calls.should be_empty
    end
  end

  it "prefers a task name over an equally close alias" do
    Project.open("# @alias tests\nrun:\n  :\ntest:\n  :") do |project|
      project.run("testx").error.should contain("Did you mean 'test'?")
    end
  end

  it "shares every route, forwards arguments to checks and bodies, and runs the task only once" do
    Project.open(<<-RUTO) do |project|
      ship: b
        log ship "$@"
      build [cc]:
        ? check "$@"
        log local "$#" "$@"
      # @alias b
      # @alias compile
      build [docker]:
        log container "$@"
      RUTO
      project.tool("cc")
      project.tool("docker")
      project.tool("check", "exit 1")
      project.tool("log")
      result = project.run("build", "ship", "compile", "b", "--", "two words", "--fast")
      result.code.should eq(0)
      project.calls.should eq(["check two words --fast", "log local 2 two words --fast", "log ship"])
      project.run("--using", "docker", "b", "--", "--release").code.should eq(0)
      project.calls.last.should eq("log container --release")
    end
  end

  it "inspects all candidates through a late alias without running any commands" do
    Project.open("build [cc]:\n  ? check\n  log local\n# @alias b\nbuild:\n  log fallback") do |project|
      project.tool("log")
      project.tool("check")
      [%w[--show], %w[--why], %w[--tree], %w[--tree --all], %w[--doctor], %w[--dry-run]].each do |flags|
        result = project.run(flags + ["b"])
        result.code.should eq(0), flags.inspect
        result.output.should eq(project.run(flags + ["build"]).output)
      end
      report = JSON.parse(project.run("--doctor", "--json", "b").output)
      report["target"].as_s.should eq("b")
      report["tasks"][0]["name"].as_s.should eq("build")
      plan = JSON.parse(project.run("--dry-run", "--json", "build", "b", "--", "a b").output)
      plan["targets"].as_a.map(&.as_s).should eq(%w[build b])
      plan["steps"].as_a.size.should eq(1)
      plan["steps"][0]["name"].as_s.should eq("build")
      plan["steps"][0]["arguments"][0].as_s.should eq("a b")
      project.calls.should be_empty
    end
  end

  it "combines aliases in declaration order across groups, listings and filtered completions" do
    Project.open(<<-RUTO) do |project|
      # @alias detached

      # @group Dev
      # Build it.
      # @alias b
      build [cc]:
        # @alias ignored
        :
      # @alias compile
      # @alias b
      build [docker]:
        :
      test [cc]:
        :
      RUTO
      project.run("--group", "Dev").output.should eq("[Dev]\n  build (b, compile)  Build it.\n")
      list = JSON.parse(project.run("--list", "--json").output).as_a
      list.size.should eq(2)
      list.first["aliases"].as_a.map(&.as_s).should eq(%w[b compile])
      list.last["aliases"].as_a.should be_empty
      project.run("--complete", "").output.lines.should eq(%w[build test b compile])
      project.run("--complete-docs", "--using", "cc", "comp").output.should eq("compile\tAlias for build\n")
      project.run("--complete", "b", "build", "--using", "").output.lines.should eq(%w[cc docker])
      project.run("--complete", "compile", "test", "--using", "").output.lines.should eq(["cc"])
    end
  end

  it "rejects malformed or ambiguous aliases before any output, rewrite or execution" do
    Project.open do |project|
      project.tool("log")
      file = File.join(project.dir, "Rutofile")
      ["# @alias\nx:", "# @alias -x\nx:", "# @alias two words\nx:", "# @alias x\nx:",
       "# @alias go\nx:", "# @alias b\nx:\n  :\nb:", "# @alias b\nx:\n  :\n# @alias b\ny:"].each do |tail|
        source = "go:\n  log go\n#{tail}\n  :"
        File.write(file, source)
        [%w[go], %w[--list --json], %w[--groups], %w[--fmt], %w[--lint]].each do |flags|
          result = project.run(flags)
          result.code.should eq(2), tail
          result.output.should be_empty
          result.error.should match(/Rutofile:\d+: .*alias/)
        end
        project.run("--complete", "").output.should be_empty
        File.read(file).should eq(source)
      end
      project.calls.should be_empty
    end
  end

  it "keeps dependency spellings through formatting and detects cycles and duplicates by task" do
    Project.open("all : b build\n# @alias b\nbuild : all") do |project|
      project.run("--fmt").code.should eq(0)
      File.read(File.join(project.dir, "Rutofile")).should eq("all: b build\n# @alias b\nbuild: all\n")
      issues = project.run("--lint")
      issues.code.should eq(2)
      issues.error.should contain("duplicate dependency 'build'")
      issues.error.should contain("all -> build -> all")
      project.run("b").error.should contain("build -> all -> build")
    end
  end
end
