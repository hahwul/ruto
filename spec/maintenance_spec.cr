require "./cli_helper"

describe "project maintenance" do
  {% unless flag?(:win32) %}
    it "honors the caller's umask when creating a starter" do
      Project.open do |project|
        {"077" => 0o600, "027" => 0o640, "022" => 0o644, "177" => 0o600}.each do |mask, mode|
          args = ["-c", %q(umask "$1" && exec "$2" -f "$1" --init), "sh", mask, Project::BINARY]
          Process.run("/bin/sh", args, chdir: project.dir).success?.should be_true
          File.info(File.join(project.dir, mask)).permissions.value.should eq(mode)
        end
        Dir.children(project.dir).sort.should eq(%w[022 027 077 177 tools])
      end
    end
  {% end %}

  it "creates an immediately runnable starter in the caller's directory and never overwrites a file" do
    Project.open("parent:\n  echo existing") do |project|
      project.run("--init", cwd: project.path).code.should eq(0)
      project.run("hello", cwd: project.path).output.should eq("Hello, Ruto!\n")
      project.run("--init").code.should eq(2)
      project.run("parent").output.should eq("existing\n")
      starter = project.run("-f", "Other", "--init")
      starter.code.should eq(0)
      starter.output.should contain("ruto -f Other hello")
      project.run("-f", "Other", "--init").error.should contain("already exists")
      File.symlink("missing", File.join(project.dir, "link"))
      project.run("--init", "-f", "link").code.should eq(2)
      File.exists?(File.join(project.dir, "missing")).should be_false
    end
  end

  it "formats headers and indentation idempotently without changing the shell text, docs or permissions" do
    original = "\uFEFF# Compile.\r\nbuild[cc,ld] :   dep  # note\r\n\t?test  -e 'a  b'\r\n\tlog  '# hi'  \r\ndep:\r\n  log setup"
    Project.open(original) do |project|
      project.tool("log")
      path = File.join(project.dir, "Rutofile")
      File.chmod(path, 0o640)
      project.run("--fmt", "--check").code.should eq(2)
      File.read(path).should eq(original)
      project.run("--fmt").code.should eq(0)
      result = File.read(path)
      result.should eq("\uFEFF# Compile.\nbuild [cc, ld]: dep  # note\n    ? test  -e 'a  b'\n    log  '# hi'  \ndep:\n    log setup\n")
      File.info(path).permissions.value.should eq(0o640)
      project.run("--fmt", "--check").code.should eq(0)
      project.run("--fmt").code.should eq(0)
      File.read(path).should eq(result)
      project.calls.should be_empty
    end
  end

  it "validates the final body before writing any normalized headers" do
    original = "# Build\nbuild[cc,ld]:   prep  # first\nbuild:prep\nprep:\n  ? check\n"
    Project.open(original) do |project|
      path = File.join(project.dir, "Rutofile")
      failure = project.run("--fmt")
      failure.code.should eq(2)
      failure.error.should contain("Rutofile:4: 'prep' has no body")
      File.read(path).should eq(original)

      File.write(path, original + "  echo done\n")
      project.run("--fmt").code.should eq(0)
      File.read(path).should eq("# Build\nbuild [cc, ld]: prep  # first\nbuild: prep\nprep:\n    ? check\n    echo done\n")
      project.run("--fmt", "--check").code.should eq(0)
    end
  end

  it "validates past an early formatting difference without altering the file" do
    original = "first:\r\n\t:\r\n" + "    # comment\n" * 2000 + "last:\n  ? missing-body\n"
    Project.open(original) do |project|
      result = project.run("--fmt", "--check")
      result.code.should eq(2)
      result.error.should contain("Rutofile:2003: 'last' has no body")
      File.read(File.join(project.dir, "Rutofile")).should eq(original)
    end
  end

  it "checks line endings, BOMs and long Unicode comments byte for byte" do
    Project.open do |project|
      path = File.join(project.dir, "Rutofile")
      ["", "\uFEFF", "\uFEFF\n", "\uFEFFgo:  # #{"메모" * 5000}\n    # note\n    ? test x\n    echo 😃  \n"].each do |source|
        File.write(path, source)
        project.run("--fmt", "--check").code.should eq(0)
        project.run("--fmt").code.should eq(0)
        File.read(path).should eq(source)
      end
      ["go:\n    :", "go:\r\n    :\n", "go:\n    :\n \t\n"].each do |source|
        File.write(path, source)
        project.run("--fmt", "--check").code.should eq(2)
        File.read(path).should eq(source)
      end
    end
  end

  it "checks ordinary command bytes and comment indentation without rewriting the file" do
    Project.open do |project|
      file = File.join(project.dir, "Rutofile")
      body = "    echo #{"한" * 50_000}  "
      ["#{body}\n", "    # note\n#{body}\n", "    ? ok\n#{body}\n"].each do |tail|
        File.write(file, "go:\n#{tail}")
        project.run("--fmt", "--check").code.should eq(0)
      end
      ["#{body}\r\n", body, "\t:\n", "  # note\n#{body}\n", "    ?  ok\n#{body}\n"].each do |tail|
        File.write(file, "go:\n#{tail}")
        project.run("--fmt", "--check").code.should eq(2)
        File.read(file).should eq("go:\n#{tail}")
      end
    end
  end

  it "compares the entire original before replacing a large file" do
    body = "  echo some text\n" * 20_000
    Project.open("go:\n#{body}  echo end") do |project|
      project.run("--fmt").code.should eq(0)
      File.read(File.join(project.dir, "Rutofile")).should eq("go:\n#{"    echo some text\n" * 20_000}    echo end\n")
      project.run("--fmt", "--check").code.should eq(0)
    end
  end

  it "leaves invalid files alone and follows a link without replacing it" do
    original = "bad syntax\n  echo hello"
    Project.open(original) do |project|
      path = File.join(project.dir, "Rutofile")
      project.run("--fmt").code.should eq(2)
      File.read(path).should eq(original)
      link = File.join(project.dir, "Tasks")
      File.symlink("Rutofile", link)
      File.write(path, "go:\n  :")
      project.run("-f", "Tasks", "--fmt").code.should eq(0)
      File.symlink?(link).should be_true
      File.read(path).should eq("go:\n    :\n")
    end
  end

  it "suggests the same explicitly selected file when checking formatting" do
    Project.open("default:\n    :\n") do |project|
      File.write(File.join(project.dir, "my tasks"), "go:\n  :")
      result = project.run("-f", "my tasks", "--fmt", "--check")
      result.code.should eq(2)
      result.error.should contain(Process.quote(["ruto", "-f", "my tasks", "--fmt"]))
    end
  end
end

describe "output modes" do
  it "keeps empty command arrays and prints only real body lines for dependency-only tasks" do
    Project.open("all: build\nbuild:\n  echo first\n  echo second") do |project|
      listing = JSON.parse(project.run("--list", "--json").output)
      listing[0]["candidates"][0]["commands"].as_a.should be_empty
      steps = JSON.parse(project.run("--dry-run", "all", "--json").output)["steps"].as_a
      steps.first["commands"].as_a.map(&.as_s).should eq(["echo first", "echo second"])
      steps.last["commands"].as_a.should be_empty
      preview = project.run("--dry-run", "all").output.lines.select(&.starts_with?("   $ "))
      preview.should eq(["   $ echo first", "   $ echo second"])
      project.run("--show", "build").output.lines.last(2).should eq(preview)
      project.run("-q", "all").output.should eq("first\nsecond\n")
    end
  end

  it "returns a single JSON plan including ordered decisions and pending checks" do
    Project.open(Project::EXAMPLE) do |project|
      %w[shards crystal docker].each { |tool| project.tool(tool) }
      result = project.run("--dry-run", "--json", "--tools", "crystal,shards,docker", "build", "test", "--", "a b", "$x")
      result.code.should eq(0)
      result.error.should be_empty
      plan = JSON.parse(result.output)
      plan["targets"].as_a.map(&.as_s).should eq(%w[build test])
      plan["tools"].as_a.map(&.as_s).should eq(%w[crystal shards docker])
      plan["without"].raw.should be_nil
      steps = plan["steps"].as_a
      steps.map(&.["name"].as_s).should eq(%w[deps build test])
      steps.first["location"].as_s.should eq("Rutofile:4")
      steps.first["check"].as_s.should eq("shards check")
      steps.first["check_status"].as_s.should eq("unknown")
      steps.first["arguments"].as_a.should be_empty
      steps[1]["check_status"].raw.should be_nil
      steps[1]["conditions"][0].as_s.should eq("crystal")
      steps[1]["dependencies"][0].as_s.should eq("deps")
      steps.last["arguments"].as_a.map(&.as_s).should eq(["a b", "$x"])
      project.calls.should be_empty
    end
  end

  it "preserves rejections, exclusions and pinned selections without printing a banner" do
    Project.open(Project::EXAMPLE) do |project|
      %w[shards crystal docker].each { |tool| project.tool(tool) }
      preview = project.run("--json", "--dry-run", "--without", "shards", "build")
      preview.code.should eq(0)
      plan = JSON.parse(preview.output)
      plan["without"][0].as_s.should eq("shards")
      step = plan["steps"][0]
      step["rejected"][1].as_s.should contain("excluded by --without")
      step["commands"][0].as_s.should eq("docker compose run --rm build")
      pinned = project.run("--dry-run", "--using", "docker", "--json", "build")
      pinned.code.should eq(0)
      step = JSON.parse(pinned.output)["steps"][0]
      step["forced_by"].as_s.should eq("docker")
      step["reason"].as_s.should contain("forced by --using docker")
      step["rejected"].as_a.should be_empty
      blocked = project.run("--json", "--dry-run", "--tools", "", "build")
      blocked.code.should eq(2)
      blocked.output.should be_empty
      blocked.error.should contain("no runnable candidate")
      project.calls.should be_empty
    end
  end

  it "exports structured candidate data without evaluating commands" do
    Project.open("# Build it.\nrun [cc,ld]:\n  ? log check\n  log body\nrun: dep\ndep:\n  log dep") do |project|
      project.tool("log")
      result = project.run("--list", "--json")
      result.code.should eq(0)
      tasks = JSON.parse(result.output).as_a
      tasks.map(&.["name"].as_s).should eq(%w[run dep])
      tasks.first["description"].as_s.should eq("Build it.")
      candidates = tasks.first["candidates"].as_a
      candidates.first["conditions"].as_a.map(&.as_s).should eq(%w[cc ld])
      candidates.first["check"].as_s.should eq("log check")
      candidates.last["dependencies"][0].as_s.should eq("dep")
      tasks.last["description"].raw.should be_nil
      project.calls.should be_empty
    end
  end

  it "keeps a quick single task to one progress line" do
    Project.open("test [cc]:\n  echo hello") do |project|
      project.tool("cc")
      result = project.run("test")
      result.code.should eq(0)
      result.output.should eq("hello\n")
      result.error.should eq("ruto │ Running   test [cc]\n")
      project.run("--verbose", "test").error.should contain("\n\nruto │ Finished  test in ")
    end
  end

  it "reports the total for a single task that takes at least a second" do
    Project.open("slow:\n  /bin/sleep 1") do |project|
      result = project.run("slow")
      result.code.should eq(0)
      result.error.should match(/\Aruto │ Running   slow\n\nruto │ Finished  slow in \d+\.\d{2} s\n\z/)
    end
  end

  it "names all requested tasks once even when one was already a dependency" do
    Project.open("first:\n  echo one\n# @alias s\nsecond: first\n  printf two") do |project|
      result = project.run("s", "first", "second")
      result.code.should eq(0)
      result.output.should eq("one\ntwo")
      result.error.should start_with("ruto │ Running   first\n\nruto │ Running   second\n\nruto │ Finished  second, first in ")
    end
  end

  it "keeps statuses and verbose commands separate from unterminated child output" do
    Project.open(<<-RUTO) do |project|
      first:
        printf first >&2
      skip: first
        ? printf check >&2
        exit 1
      run: skip
        ? printf retry >&2; exit 1
        printf part >&2
        printf tail >&2
      RUTO
      result = project.run("run")
      result.code.should eq(0)
      result.error.should contain("first\nruto │ Checking  skip")
      result.error.should contain("check\nruto │ Skipped   skip")
      result.error.should contain("retry\nruto │ Running   run")
      result.error.should contain("parttail\nruto │ Finished")
      verbose = project.run("--verbose", "run")
      verbose.error.should contain("part\n                 $ printf tail >&2")
      verbose.error.should contain("tail\nruto │ Time")
      project.run("-q", "run").error.should eq("firstcheckretryparttail")
      project.run("-q", "--profile", "run").error.should start_with("firstcheckretryparttail\nruto │ Profile\n")
    end
  end

  it "separates failures from a child's unterminated stderr even in quiet mode" do
    Project.open("bad:\n  printf 'invalid argument' >&2; exit 7") do |project|
      result = project.run("-q", "bad")
      result.code.should eq(7)
      result.error.should eq("invalid argument\nruto │ Failed    bad (exit 7)\n                 Rutofile:2\n")
    end
  end

  it "aligns checks, skipped tasks and commands across a plan" do
    Project.open("deps [cc]:\n  ? true\n  exit 1\nbuild: deps\n  ? exit 7\n  echo built") do |project|
      project.tool("cc")
      result = project.run("build")
      result.code.should eq(0)
      result.output.should eq("built\n")
      result.error.lines[0...-1].should eq([
        "ruto │ Checking  deps [cc]",
        "",
        "ruto │ Skipped   deps (check passed)",
        "ruto │ Checking  build",
        "",
        "ruto │ Running   build",
        "",
      ])
      result.error.lines.last.should start_with("ruto │ Finished  build in ")
      project.run("--verbose", "build").error.should contain("ruto │ Running   build (check exited 7)")
    end
  end

  it "keeps shell output and errors in quiet mode" do
    Project.open("go:\n  ? false\n  echo yes\n  echo warning >&2\nfail:\n  exit 17") do |project|
      result = project.run("-q", "go")
      result.output.should eq("yes\n")
      result.error.should eq("warning\n")
      failed = project.run("--quiet", "fail")
      failed.code.should eq(17)
      failed.error.should eq("\nruto │ Failed    fail (exit 17)\n                 Rutofile:6\n")
    end
  end

  it "reports decisions and elapsed times for skipped and failed steps" do
    Project.open("skip:\n  ? true\n  echo bad\nrun [no]:\n  echo bad\nrun: skip\n  exit 17") do |project|
      result = project.run("--verbose", "run")
      result.code.should eq(17)
      result.output.should be_empty
      result.error.should contain("ruto │ Rejected  run [no]")
      result.error.should contain("ruto │ Running   run (Rutofile:6)\n                 no PATH condition\n                 dependencies available: skip\n                 $ exit 17")
      result.error.lines.count(&.matches?(/^ruto │ Time      [0-9.]+ (ms|s)$/)).should eq(2)
      result.error.lines.last.should match(/^ruto │ Total     [0-9.]+ (ms|s)$/)
      result.error.should_not contain("Finished")
    end
  end

  it "offers descriptions separately from insertion text" do
    Project.open("# Build it.\nbuild [cc,ld]:\n  echo hello") do |project|
      project.run("--complete-docs", "b").output.should eq("build\tBuild it.\n")
      project.run("--complete", "b").output.should eq("build\n")
      project.run("--complete-docs", "--using", "ld", "").output.should eq("build\tBuild it.\n")
    end
  end
end
