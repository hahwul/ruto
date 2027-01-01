require "./spec_helper"

describe Ruto::Resolver do
  it "marks exactly the execution plan in a full tree with overlapping and rejected branches" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      all: first second
      first [cc]: common setup
      first [docker]: remote
      first: common
      second [cc]: setup
      second: common
      setup [pkg]: common
      remote: common
      common:
        :
      RUTO
    8.times do |mask|
      tools = Set(String).new
      %w[cc pkg docker].each_with_index { |tool, index| tools << tool if mask.bit(index) == 1 }
      resolver = Ruto::Resolver.new(tasks, simulate: tools)
      plan = resolver.resolve("all")
      picked = resolver.all_routes("all").values.flatten.select(&.selected).map(&.task)
      picked.to_set.should eq(plan.steps.map(&.task).to_set)
    end
  end

  it "reports a long broken chain once when checking the entire project" do
    input = String.build do |io|
      10_000.times { |i| io.puts "t#{i}: t#{i + 1}" }
      io.puts "t10000: t0\nanother: t42"
    end
    errors = [] of String
    resolver = Ruto::Resolver.new(Ruto::Parser.parse(input))
    resolver.each_status do |_, task, error|
      task.should be_nil
      errors << error.not_nil!
    end
    errors.size.should eq(10_002)
    errors.first.should contain("t10000 -> t0")
    errors[1].should eq("see 't0'")
    errors.last.should contain("invalid dependency 't42'")
    expect_raises(Ruto::Error, /circular dependency/) { resolver.resolve("t0") }
  end

  it "reports a shared invalid chain once while inspecting alternative routes" do
    source = String.build do |io|
      io.puts "run: first\nrun: second\nrun: second\nrun: run\nrun:\n  echo ok"
      io.puts "first: t0\nsecond: t500"
      1000.times { |i| io.puts "t#{i}: t#{i + 1}" }
      io.puts "t1000: t0"
    end
    resolver = Ruto::Resolver.new(Ruto::Parser.parse(source, "Tasks"))
    routes = [] of Ruto::Resolver::Route
    resolver.each_candidate("run") { |route| routes << route }
    routes.map(&.status).should eq(%w[invalid invalid invalid invalid available])
    routes.any?(&.selected).should be_false
    routes[0].blockers.first.should contain("t999 -> t1000 -> t0")
    routes[1].blockers.should eq(["Tasks:8: invalid dependency 't500' (see 'Tasks:1')"])
    routes[2].blockers.should eq(["Tasks:3: invalid dependency 'second' (see 'Tasks:1')"])
    routes[3].blockers.first.should contain("circular dependency: run -> run")
    expect_raises(Ruto::Error, /circular dependency: second -> t500/) { resolver.resolve("second") }
  end

  it "plans a 25,000-task chain without relying on the process stack" do
    source = String.build do |io|
      24_999.times { |i| io << "t#{i}: t#{i + 1}\n" }
      io << "t24999:\n  echo done\n"
    end
    steps = Ruto::Resolver.new(Ruto::Parser.parse(source)).resolve("t0").steps
    steps.size.should eq(25_000)
    steps.each_with_index { |step, i| step.task.name.should eq("t#{24_999 - i}") }
  end

  it "reports a deep cycle with the complete path" do
    source = String.build do |io|
      19_999.times { |i| io << "t#{i}: t#{i + 1}\n" }
      io << "t19999: t1\n"
    end
    error = expect_raises(Ruto::Error) do
      Ruto::Resolver.new(Ruto::Parser.parse(source)).resolve("t0")
    end
    message = error.message.to_s
    message.should start_with("Rutofile:20000: circular dependency: t0 -> t1 -> t2 -> ")
    message.should contain("t19998 -> t19999 -> t1.")
    message.count('>').should eq(20_000)
  end

  it "can reject a deep unavailable route and keep only the fallback" do
    source = String.build do |io|
      10_000.times { |i| io << "t#{i}: t#{i + 1}\n" }
      io << "t10000 [missing]:\n  echo blocked\nt0:\n  echo fallback\n"
    end
    plan = Ruto::Resolver.new(Ruto::Parser.parse(source), nil).resolve("t0")
    plan.steps.size.should eq(1)
    plan.steps.first.task.commands.first.text.should eq("echo fallback")
    plan.steps.first.rejected.size.should eq(10_001)
    plan.steps.first.rejected.last.should contain("t10000 [missing]")
  end

  it "shares tool probes within an inventory and refreshes them for the next one" do
    with_temp_dir do |dir|
      resolver = Ruto::Resolver.new(Ruto::Parser.parse("run [cc]:\n  :"), dir)
      inventory = resolver.each_status
      resolver.executable("cc").should be_nil
      File.write(File.join(dir, "cc"), "#!/bin/sh\n", perm: 0o700)
      inventory.first[3].should eq("missing tool 'cc'")
      resolver.each_status.first[1].not_nil!.name.should eq("run")
    end
  end

  it "refreshes both present and missing executables between resolutions" do
    with_temp_dir do |dir|
      tool = File.join(dir, "optional")
      tasks = Ruto::Parser.parse("build [optional]:\n  local\nbuild:\n  fallback")
      resolver = Ruto::Resolver.new(tasks, dir)
      resolver.resolve("build").steps.first.executable.should be_nil
      File.write(tool, "#!/bin/sh\n", perm: 0o700)
      resolver.resolve("build").steps.first.executable.should eq(tool)
      File.chmod(tool, 0o600)
      resolver.resolve("build").steps.first.executable.should be_nil
    end
  end

  it "streams reasons in order with custom separators and JSON escaping" do
    task = Ruto::Parser.parse("go [os:linux, file:x, cc]: one two").first
    step = Ruto::Selection.new(task, "/my \"tool\"/cc", [] of String, forced: "cc")
    parts = ["forced by --using cc", "OS matches linux", "found file x", "found /my \"tool\"/cc", "dependencies available: one, two"]
    step.reason("\n").should eq(parts.join('\n'))
    json = JSON.build { |builder| builder.string { |io| step.write_reason(io) } }
    JSON.parse(json).as_s.should eq(parts.join(", "))
  end

  it "keeps tool and file order independent of condition placement" do
    tasks = Ruto::Parser.parse("go [file:first, cc, file:second, ld]:\n  :")
    resolver = Ruto::Resolver.new(tasks, simulate: Set(String).new)
    with_temp_dir do |dir|
      Dir.cd(dir) do
        resolver.missing_conditions(tasks.first).should eq([
          "'cc' missing from simulated tools", "'ld' missing from simulated tools",
          "missing file 'first'", "missing file 'second'",
        ])
      end
    end
    tasks.first.tools.should eq(%w[cc ld])
    tasks.first.files.should eq(%w[first second])
  end

  it "stops at the first runnable candidate, even when it has no condition" do
    tasks = Ruto::Parser.parse("x:\n  first\nx [sh]:\n  second\nx:\n  third")
    step = Ruto::Resolver.new(tasks, "/bin").resolve("x").steps.first
    step.task.commands.first.text.should eq("first")
    step.rejected.should be_empty
  end

  it "requires an executable file on PATH and accepts a symlink to one" do
    with_temp_dir do |dir|
      Dir.mkdir(File.join(dir, "folder"))
      File.write(File.join(dir, "plain"), "data", perm: 0o600)
      File.symlink("/bin/sh", File.join(dir, "link"))
      tasks = Ruto::Parser.parse(<<-RUTO)
        run [folder]:
            echo directory
        run [plain]:
            echo file
        run [link]:
            echo executable
        RUTO
      result = Ruto::Resolver.new(tasks, dir).resolve("run").steps.first
      result.task.condition.should eq("link")
      result.executable.should eq(File.join(dir, "link"))
      result.rejected.size.should eq(2)
    end
  end

  it "skips a non-executable match and uses the first runnable file on PATH" do
    with_temp_dir do |dir|
      paths = ["not executable", "first match", "second match"].map do |name|
        path = File.join(dir, name)
        Dir.mkdir(path)
        File.write(File.join(path, "tool"), "#!/bin/sh\n", perm: name == "not executable" ? 0o600 : 0o700)
        path
      end
      tasks = Ruto::Parser.parse("build [tool]:\n    tool")
      plan = Ruto::Resolver.new(tasks, paths.join(':')).resolve("build")
      plan.steps.first.executable.should eq(File.join(paths[1], "tool"))
    end
  end

  it "groups rejection reasons by candidate in declaration order" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      run: first
      run: second
      run:
          echo fallback
      first [x]:
          echo x
      second [y]:
          echo y
      RUTO
    step = Ruto::Resolver.new(tasks, nil).resolve("run").steps.first
    step.rejected.map(&.split.first).should eq(%w[run first run second])
  end

  it "discards runnable prerequisites of rejected candidates at any depth" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      build: prepare compile
          echo local
      prepare:
          ? echo check
          echo prepare
      compile: toolchain
      toolchain [missing]:
          echo toolchain
      build: remote
          echo remote
      remote [other]:
          echo other
      remote:
          echo fallback
      RUTO
    plan = Ruto::Resolver.new(tasks, nil).resolve("build")
    plan.steps.map(&.task.name).should eq(%w[remote build])
    plan.steps.first.rejected.first.should contain("other")
    plan.steps.last.rejected.should eq([
      "build (Rutofile:1): requires compile",
      "compile (Rutofile:6): requires toolchain",
      "toolchain [missing] (Rutofile:7): 'missing' missing or not executable on PATH",
    ])
    plan.steps.last.task.commands.first.text.should eq("echo remote")
  end

  it "retains pinned options when a requested task is reached as a prerequisite first" do
    tasks = Ruto::Parser.parse("all [cc]: build\nbuild [ld]:\n  ld\nbuild [cc]:\n  cc")
    resolver = Ruto::Resolver.new(tasks, simulate: Set{"ld", "cc"})
    pinned = resolver.resolve(%w[all build], "cc")
    pinned.steps.map(&.task.condition).should eq(%w[cc cc])
    resolver.resolve("all").steps.first.task.condition.should eq("ld")
  end

  it "handles available and blocked leaves in both root and dependency positions" do
    tasks = Ruto::Parser.parse("all: yes no yes\nall: yes\nyes [cc]:\n  :\nno [ld]:\n  :")
    resolver = Ruto::Resolver.new(tasks, simulate: Set{"cc"})
    plan = resolver.resolve("all")
    plan.steps.map(&.task.name).should eq(%w[yes all])
    plan.steps.last.rejected.size.should eq(2)
    resolver.each_status.to_a.last[3].should eq("missing tool 'ld'")
    expect_raises(Ruto::Error, /no runnable candidate/) { resolver.resolve("no") }
  end

  it "visits shared dependencies once in left-to-right, depth-first order" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      all: b a b
      a: shared
          echo a
      b: setup shared
          echo b
      shared:
          echo shared
      setup:
          echo setup
      RUTO
    plan = Ruto::Resolver.new(tasks).resolve("all")
    plan.steps.map(&.task.name).should eq(%w[setup shared b a all])
  end

  it "reuses postorder across independent targets, pinned routes and repeat visits" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      first [missing]: extra
      first [cc]: a common
      second [cc]: common b
      a: common
      b: common
      common [cc]:
        :
      extra:
        :
      RUTO
    resolver = Ruto::Resolver.new(tasks, simulate: Set{"cc"})
    roots = %w[first second common first]
    [nil, "cc"].each do |tool|
      steps = resolver.resolve(roots, tool, ["arg"]).steps
      steps.map(&.task.name).should eq(%w[common a first b second])
      steps[2].arguments.should eq(["arg"])
      steps[2].rejected.size.should eq(tool ? 0 : 1)
    end
  end

  it "keeps a shared prerequisite at the position required by the winning route" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      build: shared missing
      build: second shared
      shared:
          echo shared
      missing [no]:
          echo no
      second:
          echo second
      RUTO
    plan = Ruto::Resolver.new(tasks, nil).resolve("build")
    plan.steps.map(&.task.name).should eq(%w[second shared build])
  end

  it "includes the path and referring line for a cycle" do
    tasks = Ruto::Parser.parse("start: a\na: b\nb: a")
    expect_raises(Ruto::Error, /Rutofile:3: circular dependency: start -> a -> b -> a/) do
      Ruto::Resolver.new(tasks).resolve("start")
    end
  end

  it "identifies all unavailable dependencies without repeating a shared failure" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      all: a b
      a: common
      b: common
      common [first]:
          echo first
      common [second]:
          echo second
      RUTO
    error = expect_raises(Ruto::Error) { Ruto::Resolver.new(tasks, nil).resolve("all") }
    lines = error.message.to_s.lines
    lines.should contain("  all (Rutofile:1): requires a, b")
    lines.count(&.includes?("common [first]")).should eq(1)
    lines.count(&.includes?("common [second]")).should eq(1)
  end

  it "reports an undefined dependency at the header that references it" do
    tasks = Ruto::Parser.parse("a: b\nb: absent")
    expect_raises(Ruto::Error, /Rutofile:2: undefined task 'absent' required by 'b'/) do
      Ruto::Resolver.new(tasks).resolve("a")
    end
  end
end
