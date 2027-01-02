require "./cli_helper"

describe "ruto --why" do
  it "identifies the selected implementation when two candidates use the same tool" do
    Project.open(<<-RUTO) do |project|
      deps [pkg]:
          cc prepare
      # Build with the package manager.
      build [cc]: deps
          cc managed
      # Build with the compiler alone.
      build [cc]:
          ? cc check
          cc standalone
      build [cc]: undefined
      RUTO
      project.tool("cc")
      project.tool("pkg")
      local = project.run("--why", "build")
      local.code.should eq(0)
      local.output.should start_with("ruto │ Selected  build [cc] #1\n       Build with the package manager.\n")
      local.output.should contain("Prerequisites\n  ✓ deps [pkg] (Rutofile:1)")
      local.output.should contain("Skipped 2 later candidates")
      local.output.should_not contain("compiler alone")

      fallback = project.run("--why", "build", "--without", "pkg")
      fallback.code.should eq(0)
      fallback.output.should start_with("ruto │ Selected  build [cc] #2\n       Build with the compiler alone.\n       Simulated PATH without: pkg\n")
      fallback.output.should contain("requires deps")
      fallback.output.should contain("Skipped 1 later candidate")
      fallback.output.should_not contain("cc check")
      fallback.output.should_not contain("cc standalone")
      project.calls.should be_empty
    end
  end

  it "uses the --show number and source location through an alias and a pinned tool" do
    Project.open do |project|
      File.write(File.join(project.dir, "Team tasks"), <<-RUTO)
        build [docker]:
            docker build
        build [cc]: deps
            cc managed
        # @alias b
        build [cc]:
            cc standalone
        deps [pkg]:
            pkg install
        RUTO
      project.tool("cc")
      project.tool("docker")
      result = project.run("-f", "Team tasks", "--why", "b", "--using", "cc")
      result.code.should eq(0)
      result.output.should start_with("ruto │ Selected  build [cc] #3\n       Team tasks:6\n")
      result.output.should contain("forced by --using cc")
      result.output.should_not contain("docker")
      project.run("-f", "Team tasks", "--show", "b").output.should contain("3. build [cc] (Team tasks:6)")
      project.calls.should be_empty
    end
  end

  it "identifies a shared prerequisite once even when its conditions are reordered" do
    Project.open(<<-RUTO) do |project|
      all: build test
      test: build
      build [cc, ld]: deps
          cc managed
      # Link directly.
      build [ld, cc]:
          cc standalone
      deps [pkg]:
          pkg install
      RUTO
      result = project.run("--why", "all", "--tools", "cc,ld")
      result.code.should eq(0)
      result.output.should start_with("ruto │ Selected  all\n       Simulated tools: cc, ld\n\n")
      result.output.should contain("✓ build [ld, cc] (Rutofile:6) #2 · Link directly.\n    found ld (simulated), cc (simulated)")
      result.output.lines.count(&.includes?("#2")).should eq(1)
    end
  end

  it "distinguishes unconditional candidates with identical descriptions" do
    Project.open("# Run.\nrun: setup\n# Run.\nrun:\n    :\nsetup [cc]:\n    :") do |project|
      project.run("--why", "run").output.should start_with("ruto │ Selected  run #2\n       Run.\n")
      project.tool("cc")
      project.run("--why", "run").output.should start_with("ruto │ Selected  run #1\n       Run.\n")
      project.calls.should be_empty
    end
  end

  it "traces rejected prerequisites to the missing tool and stops at the winner" do
    Project.open(<<-RUTO) do |project|
      build [cc]: deps
          log local
      build [docker]:
          ? log check
          log container
      build [later]: undefined
      deps: prepare
      prepare [make]:
          log setup
      RUTO
      project.tool("log")
      explained = project.run("--why", "build", "--tools", "cc,docker,later")
      explained.code.should eq(0)
      explained.output.should start_with("ruto │ Selected  build [docker]\n       Simulated tools: cc, docker, later\n\n")
      explained.output.should contain("✗ build [cc] (Rutofile:1)\n    requires deps")
      explained.output.should contain("↳ deps (Rutofile:7)\n      requires prepare")
      explained.output.should contain("↳ prepare [make] (Rutofile:8)\n        'make' missing from simulated tools")
      explained.output.should contain("✓ build [docker] (Rutofile:3)\n    found docker (simulated)")
      explained.output.should contain("Skipped 1 later candidate after the first complete match.")
      explained.output.should_not contain("undefined")
      explained.output.should_not contain("log ")
      explained.error.should be_empty
      project.calls.should be_empty
    end
  end

  it "explains a shared prerequisite's own fallback once and honors -f and --without" do
    Project.open do |project|
      File.write(File.join(project.dir, "Team tasks"), <<-RUTO)
        all: a b
        a: base
        b: base
        base [cc]:
            cc local
        base:
            cc fallback
        RUTO
      project.tool("cc")
      result = project.run("-f", "Team tasks", "--why", "all", "--without", "cc")
      result.code.should eq(0)
      result.output.should start_with("ruto │ Selected  all\n")
      result.output.should contain("✗ base [cc] (Team tasks:4)\n    'cc' excluded by --without")
      result.output.lines.count(&.includes?("✓ base ")).should eq(1)
      result.output.should contain("✓ a (Team tasks:2)")
      result.output.should contain("✓ b (Team tasks:3)")
      project.calls.should be_empty
    end
  end

  it "explains the same pinned route and failures as a dry run" do
    Project.open(Project::EXAMPLE) do |project|
      %w[crystal shards docker].each { |tool| project.tool(tool) }
      pinned = project.run("--why", "--using", "docker", "build")
      pinned.code.should eq(0)
      pinned.output.should start_with("ruto │ Selected  build [docker]\n")
      pinned.output.should contain("forced by --using docker")
      pinned.output.should_not contain("shards")
      pinned.output.should_not contain("Skipped")
      [%w[--without shards --using crystal build], ["--tools", "", "build"], ["buid"]].each do |args|
        failed = project.run(["--why"] + args)
        failed.code.should eq(2)
        failed.error.should eq(project.run(["--dry-run"] + args).error)
      end
      project.calls.should be_empty
    end
  end
end

describe "ruto --doctor --json" do
  {% if flag?(:linux) %}
    it "rejects non-UTF-8 tool paths before writing JSON without affecting execution" do
      Project.open("safe:\n  :\nother [cc]:\n  echo ok") do |project|
        project.tool("cc")
        path = File.join(project.dir, "tools\xFF")
        File.symlink(project.path, path)
        [%w[--doctor --json], %w[--doctor other --json], %w[--dry-run other --json]].each do |args|
          result = project.run(args, path: path)
          result.code.should eq(2)
          result.output.should be_empty
          result.error.should contain("UTF-8 executable paths")
        end
        project.run("--doctor", "safe", "--json", path: path).code.should eq(0)
        project.run("--dry-run", "safe", "--json", path: path).code.should eq(0)
        project.run("--doctor", "--json", "--tools", "cc", path: path).code.should eq(0)
        project.run("other", path: path).output.should eq("ok\n")
      end
    end

    it "rejects a non-UTF-8 discovered location and accepts a relative filename" do
      Project.open do |project|
        dir = File.join(project.dir, "app\xFF")
        child = File.join(dir, "child")
        Dir.mkdir_p(child)
        File.write(File.join(dir, "Rutofile"), "run:\n  echo hi\n")
        [%w[--list --json], %w[--doctor --json], %w[--dry-run run --json]].each do |args|
          result = project.run(args, cwd: child)
          result.code.should eq(2)
          result.output.should be_empty
          result.error.should contain("UTF-8 Rutofile path")
          relative = project.run(["-f", "../Rutofile"] + args, cwd: child)
          relative.code.should eq(0)
          relative.output.should contain("../Rutofile:1")
        end
        project.run("--web", cwd: child).error.should contain("--web requires a UTF-8 Rutofile path")
        project.run("--groups", "--json", cwd: child).output.should eq("[]\n")
        project.run("run", cwd: child).output.should eq("hi\n")
      end
    end
  {% end %}

  it "exports the project inventory with real paths, selections and immediate blockers" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("crystal")
      project.tool("docker")
      result = project.run("--doctor", "--json")
      result.code.should eq(0)
      result.error.should be_empty
      report = JSON.parse(result.output)
      report["target"].raw.should be_nil
      report["simulated"].as_bool.should be_false
      tools = report["tools"].as_a
      tools.map(&.["name"].as_s).should eq(%w[crystal shards docker])
      tools[1]["available"].as_bool.should be_false
      tools[1]["path"].raw.should be_nil
      tools.last["path"].as_s.should eq(File.join(project.path, "docker"))
      tasks = report["tasks"].as_a
      tasks.map(&.["name"].as_s).should eq(%w[fmt deps build test release])
      tasks.first["status"].as_s.should eq("available")
      tasks[1]["status"].as_s.should eq("unavailable")
      tasks[1]["selected"].raw.should be_nil
      tasks[1]["reason"].as_s.should eq("missing tool 'shards'")
      tasks[2]["status"].as_s.should eq("available")
      tasks[2]["selected"]["conditions"][0].as_s.should eq("docker")
      tasks[2]["selected"]["location"].as_s.should eq("Rutofile:11")
      tasks.last["reason"].as_s.should eq("blocked by 'test'")
      project.calls.should be_empty
    end
  end

  it "includes all candidates of one task, without exposing or running commands" do
    Project.open(<<-RUTO) do |project|
      build [cc]: prep
          log private-local
      build [docker]:
          ? log private-check
          log private-container
      build:
          log private-fallback
      prep [make]:
          log private-prep
      other [unrelated]:
          log private-unrelated
      RUTO
      project.tool("log")
      result = project.run("--json", "--tools", "cc,docker", "--doctor", "build")
      result.code.should eq(0)
      result.output.should_not contain("private-")
      report = JSON.parse(result.output)
      report["target"].as_s.should eq("build")
      report["simulated"].as_bool.should be_true
      report["simulation"]["tools"].as_a.map(&.as_s).should eq(%w[cc docker])
      tools = report["tools"].as_a
      tools.map(&.["name"].as_s).should eq(%w[cc make docker])
      tools.all? { |tool| tool["path"].raw.nil? }.should be_true
      tools.last["available"].as_bool.should be_true
      report["tasks"].as_a.size.should eq(1)
      task = report["tasks"][0]
      task["selected"]["location"].as_s.should eq("Rutofile:3")
      routes = task["candidates"].as_a
      routes.map(&.["status"].as_s).should eq(%w[unavailable available available])
      routes.map(&.["selected"].as_bool).should eq([false, true, false])
      routes[0]["dependencies"][0].as_s.should eq("prep")
      routes[0]["blockers"][1].as_s.should contain("'make' missing")
      project.calls.should be_empty
    end
  end

  it "distinguishes exclusions from missing tools and respects an empty simulation" do
    Project.open("build [cc, file:Makefile]:\n  cc main.c") do |project|
      project.tool("cc")
      result = project.run("--doctor", "build", "--json", "--without", "cc")
      result.code.should eq(0)
      report = JSON.parse(result.output)
      report["simulation"]["without"][0].as_s.should eq("cc")
      report["tools"][0]["excluded"].as_bool.should be_true
      report["tools"][0]["available"].as_bool.should be_false
      report["tasks"][0]["candidates"][0]["blockers"].as_a.map(&.as_s).should eq([
        "'cc' excluded by --without", "missing file 'Makefile'",
      ])
      empty = JSON.parse(project.run("--doctor", "--json", "--tools", "").output)
      empty["simulation"]["tools"].as_a.should be_empty
      empty["tools"][0]["excluded"].as_bool.should be_false
      empty["tasks"][0]["status"].as_s.should eq("unavailable")
      project.calls.should be_empty
    end
  end

  it "reports invalid definitions as structured diagnostics with exit 2" do
    Project.open("bad: missing\nbad:\n  echo unreachable\ncycle: cycle\nok:\n  echo ok") do |project|
      all = project.run("--doctor", "--json")
      all.code.should eq(2)
      all.error.should be_empty
      tasks = JSON.parse(all.output)["tasks"].as_a
      tasks.map(&.["status"].as_s).should eq(%w[invalid invalid available])
      tasks.first["reason"].as_s.should contain("undefined task 'missing'")
      tasks[1]["reason"].as_s.should contain("cycle -> cycle")
      focused = project.run("--doctor", "bad", "--json")
      focused.code.should eq(2)
      task = JSON.parse(focused.output)["tasks"][0]
      task["selected"].raw.should be_nil
      task["candidates"][0]["status"].as_s.should eq("invalid")
      task["candidates"][1]["selected"].as_bool.should be_false
    end
  end

  it "returns empty arrays for an empty project and never writes partial JSON on input errors" do
    Project.open("# empty") do |project|
      result = project.run("--doctor", "--json")
      result.code.should eq(0)
      report = JSON.parse(result.output)
      report["tasks"].as_a.should be_empty
      report["tools"].as_a.should be_empty
      ["run:\n  echo hi", "not a header"].each do |source|
        File.write(File.join(project.dir, "Rutofile"), source)
        failed = project.run("--doctor", "--json", "absent")
        failed.code.should eq(2)
        failed.output.should be_empty
        failed.error.should start_with("ruto: ")
      end
    end
  end
end
