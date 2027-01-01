require "./cli_helper"

describe "route simulation" do
  it "requires Crystal to plan and run the hello formatter" do
    Project.open(Project::EXAMPLE) do |project|
      report = project.run("--doctor", "fmt", "--json", "--tools", "")
      report.code.should eq(0)
      JSON.parse(report.output)["tasks"][0]["status"].as_s.should eq("unavailable")

      preview = project.run("--dry-run", "--tools", "", "fmt")
      preview.code.should eq(2)
      preview.error.should contain("'crystal' missing from simulated tools")
      project.run("fmt").code.should eq(2)

      project.tool("crystal")
      project.run("fmt").code.should eq(0)
      project.calls.should eq(["crystal tool format"])
    end
  end

  it "resolves an exact virtual PATH, including absent executables, without running anything" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("shards")
      plan = project.run("--dry-run", "--tools", "crystal,docker", "build")
      plan.code.should eq(0)
      plan.output.should contain("Simulated tools: crystal, docker")
      plan.output.should contain("'shards' missing from simulated tools")
      plan.output.should contain("1. build [docker]")
      plan.output.should_not contain("$ crystal build")
      project.run("--dry-run", "--tools", "crystal,shards", "build").output.should contain("2. build [crystal]")
      project.run("--dry-run", "--tools", "crystal", "build").code.should eq(2)
      empty = project.run("--dry-run", "--tools", "", "build")
      empty.code.should eq(2)
      empty.output.should contain("Simulated tools: (none)")
      empty.error.should contain("Check the simulated tools")
      project.calls.should be_empty
    end
  end

  it "subtracts tools from the real PATH and leaves the next invocation unchanged" do
    Project.open(Project::EXAMPLE) do |project|
      %w[crystal shards docker].each { |tool| project.tool(tool) }
      result = project.run("--dry-run", "--without", "shards", "build")
      result.output.should contain("excluded by --without")
      result.output.should contain("1. build [docker]")
      project.run("--dry-run", "--without", "docker", "--without", "shards", "build").code.should eq(2)
      project.run("--dry-run", "build").output.should contain("2. build [crystal]")
      project.calls.should be_empty
    end
  end

  it "refuses to simulate execution or mix incompatible flags" do
    Project.open("run:\n  log ran") do |project|
      project.tool("log")
      [
        %w[--tools log run], %w[--without log run], %w[--tools log --without log --dry-run run],
        %w[--tools a,,b --dry-run run], %w[--without a/b --tree run], %w[--all run],
        %w[--quiet --verbose run], %w[--check run], %w[--json run], %w[--tree --all --using log run],
        %w[--verbose --dry-run run], %w[--tree], %w[--doctor run run], %w[--init --tools a],
      ].each { |args| project.run(args).code.should eq(2) }
      project.calls.should be_empty
    end
  end
end

describe "conditions" do
  it "requires every tool, including for a pinned route, with order preserved" do
    Project.open("build [cc,  linker]:\n  cc local\nbuild [docker]:\n  docker compose") do |project|
      %w[cc docker].each { |tool| project.tool(tool) }
      project.run("build").code.should eq(0)
      project.run("--using", "cc", "build").error.should contain("'linker' missing")
      project.tool("linker")
      project.run("--using", "linker", "build").code.should eq(0)
      project.calls.should eq(["docker compose", "cc local"])
      project.run("--complete", "--using", "").output.lines.should eq(%w[cc linker docker])
      project.run("--complete", "--tools", "cc,l").output.should eq("cc,linker\n")
    end
  end

  it "resolves OS conditions without probing them as executable names" do
    tasks = Ruto::Parser.parse("go [os:macos, cc]:\n  echo mac\ngo [os:linux]:\n  echo linux\ngo [os:windows]:\n  echo win")
    %w[macos linux windows].each do |os|
      result = Ruto::Resolver.new(tasks, simulate: Set{"cc"}, os: os).resolve("go")
      result.steps.first.task.os.should eq(os)
      result.steps.first.reason.should contain("OS matches #{os}")
    end
    expect_raises(Ruto::Error, /current OS: other/) { Ruto::Resolver.new(tasks, os: "other").resolve("go") }
  end

  it "tests files relative to the chosen Rutofile, including in a simulation" do
    Project.open("run [file:tools/input, cc]:\n  echo yes\nrun:\n  echo no") do |project|
      project.run("--dry-run", "--tools", "cc", "run").output.should contain("missing file 'tools/input'")
      File.write(File.join(project.path, "input"), "ok")
      result = project.run("--tree", "--tools", "cc", "run", cwd: project.path)
      result.output.should contain("run [file:tools/input, cc]")
      project.run("--complete", "--using", "").output.should eq("cc\n")
    end
  end

  it "rejects empty, duplicate, unknown and conflicting conditions" do
    ["a,", ",a", "a,,b", "tool,tool", "os:unknown", "os:linux, os:macos", "file:", "a | b"].each do |guard|
      expect_raises(Ruto::Error, /Rutofile:1/) { Ruto::Parser.parse("run [#{guard}]:\n  echo test") }
    end
  end

  it "finds a shadowed superset even when guards are reordered" do
    tasks = Ruto::Parser.parse("build [cc]:\n  cc\nbuild [os:linux, cc, ld]:\n  ld\nbuild [ld]:\n  ld")
    Ruto::Linter.new(tasks).issues.size.should eq(1)
  end
end

describe "route inspection" do
  it "prints a single report heading before details and leaves both trees unbranded" do
    Project.open(Project::EXAMPLE) do |project|
      {"--why" => "Selected  build [docker]", "--show" => "Routes    build",
       "--dry-run" => "Dry run   (no commands executed)", "--doctor" => "Doctor    build"}.each do |flag, heading|
        result = project.run(flag, "build", "--tools", "docker")
        result.code.should eq(0)
        result.output.should start_with("ruto │ #{heading}\n       Simulated tools: docker\n\n")
        result.output.lines.count(&.starts_with?("ruto │")).should eq(1)
      end
      project.run("--tree", "build", "--tools", "docker").output.should eq("Simulated tools: docker\nbuild [docker]\n")
      project.run("--tree", "--all", "build").output.should start_with("build\n├── ")
      project.calls.should be_empty
    end
  end

  it "explains where file guards are checked before any prerequisite runs" do
    Project.open("publish: artifact\nartifact [file:dist/app]: build\nbuild:\n  log build") do |project|
      project.tool("log")
      %w[--dry-run --doctor].each do |mode|
        result = project.run(mode, "publish", cwd: project.path)
        result.code.should eq(mode == "--doctor" ? 0 : 2)
        report = result.output + result.error
        report.should contain("missing file 'dist/app'")
        report.should contain(File.realpath(project.dir))
        report.should contain("before any task runs")
        report.should_not contain("Check PATH")
      end
      project.calls.should be_empty
    end
  end

  it "does not recommend changing PATH when only the OS prevents selection" do
    other = Ruto::Resolver::HOST_OS == "linux" ? "macos" : "linux"
    Project.open("run [os:#{other}]:\n  echo wrong") do |project|
      result = project.run("run")
      result.code.should eq(2)
      result.error.should contain("current OS")
      result.error.should_not contain("Check PATH")
    end
  end

  it "keeps the simulation when suggesting a follow-up inspection" do
    Project.open("run [cc]:\n  cc") do |project|
      project.tool("cc")
      project.run("--doctor", "--without", "cc").output.should contain("ruto --without cc --show")
      project.run("--doctor", "--tools", "").output.should contain(Process.quote(["ruto", "--tools", ""]) + " --show")
      project.calls.should be_empty
    end
  end

  it "prints the same winners as the plan, with a shared dependency once" do
    Project.open(Project::EXAMPLE) do |project|
      result = project.run("--tree", "--tools", "crystal,shards,docker", "release")
      result.code.should eq(0)
      result.output.lines[1..].should eq([
        "release", "├── build [crystal]", "│   └── deps [shards]",
        "└── test [crystal]", "    └── deps [shards] (shared)",
      ])
      pinned = project.run("--tree", "--tools", "crystal,shards,docker", "--using", "docker", "build")
      pinned.output.lines.last.should eq("build [docker]")
      project.run("--tree", "--tools", "docker", "release").code.should eq(2)
      project.calls.should be_empty
    end
  end

  it "walks only winning edges when a rejected route has runnable prerequisites" do
    Project.open(<<-RUTO) do |project|
      run: unused shared blocked
      run: other shared
      unused:
        :
      other: shared
      shared:
        :
      blocked [missing]:
        :
      RUTO
      result = project.run("--tree", "run")
      result.code.should eq(0)
      result.output.lines.should eq(["run", "├── other", "│   └── shared", "└── shared (shared)"])
      blocked = project.run("--tree", "blocked")
      blocked.code.should eq(2)
      blocked.output.should be_empty
      blocked.error.should eq(project.run("--dry-run", "blocked").error)
    end
  end

  it "shows blocked and available branches including nested alternatives" do
    Project.open(Project::EXAMPLE) do |project|
      result = project.run("--tree", "--all", "--tools", "crystal,docker", "build")
      result.code.should eq(0)
      result.output.should contain("✗ [crystal]")
      result.output.should contain("✗ [shards]")
      result.output.should contain("✓ [docker]")
      project.calls.should be_empty
    end
  end

  it "never marks a runnable dependency of a rejected branch as selected" do
    Project.open(Project::EXAMPLE) do |project|
      fallback = project.run("--tree", "--all", "--tools", "shards,docker", "build")
      fallback.output.should contain("✓ [shards]")
      fallback.output.should_not contain("[shards] (selected)")
      fallback.output.should contain("✓ [docker] (selected)")
      unavailable = project.run("--tree", "--all", "--tools", "shards", "build")
      unavailable.code.should eq(0)
      unavailable.output.should_not contain("(selected)")
    end
  end

  it "diagnoses missing prerequisites and suggests a usable command" do
    Project.open(Project::EXAMPLE) do |project|
      %w[crystal docker].each { |tool| project.tool(tool) }
      result = project.run("--doctor", "build")
      result.code.should eq(0)
      result.output.should contain("Install 'shards'")
      result.output.should contain("ruto --using docker build")
      result.output.should_not contain("$ docker")
      project.calls.should be_empty
    end
  end

  it "stops on cycles and reports unknown nodes" do
    Project.open("a: b\nb: a\nunknown: typo") do |project|
      project.run("--tree", "a").error.should contain("a -> b -> a")
      project.run("--tree", "--all", "a").code.should eq(2)
      project.run("--tree", "--all", "unknown").code.should eq(2)
      project.run("--doctor", "a").code.should eq(2)
    end
  end

  it "distinguishes back edges from shared dependencies even in blocked alternatives" do
    Project.open("start: build\nbuild [missing]: start\nbuild:\n  echo ok") do |project|
      project.run("--tree", "start").code.should eq(0)
      result = project.run("--tree", "--all", "start")
      result.code.should eq(2)
      result.error.should contain("Rutofile:2")
      result.error.should contain("start -> build -> start")
      result.output.should be_empty
    end
  end

  it "does not let a cached selection hide a cycle in another candidate" do
    Project.open("run: step\nstep: a\na:\n  echo ok\na: step") do |project|
      result = project.run("--tree", "--all", "run")
      result.code.should eq(2)
      result.error.should contain("Rutofile:5")
      result.error.should contain("step -> a -> step")
      result.output.should be_empty
    end
  end

  it "locates undefined tasks even when the referring condition is false" do
    Project.open("build [missing]: bundl\nbuild:\n  :\nbundle:\n  :") do |project|
      result = project.run("--tree", "--all", "build")
      result.code.should eq(2)
      result.error.should contain("Rutofile:1: undefined task 'bundl' required by 'build'")
      result.error.should contain("Did you mean 'bundle'?")
      result.output.should be_empty
    end
  end

  it "marks the first complete route in each group without inspecting unrelated branches" do
    source = "run [no]: dep\nrun [cc]: dep\nrun [docker]: dep\ndep:\n  :\nbroken: broken"
    Project.open(source) do |project|
      result = project.run("--tree", "--all", "--tools", "cc,docker", "run")
      result.code.should eq(0)
      result.output.should contain("✓ [cc] (selected)")
      result.output.should contain("✓ [docker]")
      result.output.should_not contain("[docker] (selected)")
      result.output.lines.count(&.includes?("dep (shared)")).should eq(2)
      result.output.lines.count(&.includes?("(selected)")).should eq(2)
    end
  end

  it "recommends a distinguishing tool when two runnable alternatives share a guard" do
    Project.open("run [cc, ld]:\n  echo first\nrun [cc, lld]:\n  echo second") do |project|
      %w[cc ld lld].each { |name| project.tool(name) }
      result = project.run("--doctor", "run")
      result.output.should contain("ruto --using cc run")
      result.output.should contain("ruto --using lld run")
      project.run("--using", "lld", "run").output.should eq("second\n")
    end
  end

  it "reports incompatible OS requirements without advising an irrelevant install" do
    other = Ruto::Resolver::HOST_OS == "linux" ? "macos" : "linux"
    Project.open("run [os:#{other}, platform_tool]:\n  :\nrun [compiler]:\n  :") do |project|
      result = project.run("--doctor", "run")
      result.output.should contain("requires #{other}")
      result.output.should_not contain("Install 'platform_tool'")
      result.output.should contain("Install 'compiler'")
    end
  end
end
