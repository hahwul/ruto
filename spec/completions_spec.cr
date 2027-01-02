require "./cli_helper"

describe "shell completions" do
  it "offers group names, filters list options and keeps metadata out of task descriptions" do
    Project.open("# @group Dev tools\n# Build.\nbuild:\n  log run\n# @group Docs\ndocs: build") do |project|
      project.tool("log")
      project.run("--complete", "--g").output.lines.should eq(%w[--graph --groups --group])
      project.run("--complete", "--group", "D").output.lines.should eq(["Dev tools", "Docs"])
      project.run("--complete", "--list", "--group=Dev").output.should eq("--group=Dev tools\n")
      project.run("--complete", "--json", "--groups", "").output.should be_empty
      project.run("--complete", "--groups", "--j").output.should eq("--json\n")
      project.run("--complete", "--group", "Docs", "--").output.lines.should eq(%w[--file --list --json])
      project.run("--complete", "--group=Docs", "").output.should be_empty
      project.run("--complete", "--dry-run", "--g").output.should be_empty
      project.run("--complete", "build", "--g").output.should eq("--graph\n")
      project.run("--complete-docs", "b").output.should eq("build\tBuild.\n")
      File.write(File.join(project.dir, "Other"), "# @group Other\nx:\n  :")
      project.run("--complete", "-f", "Other", "--group", "").output.should eq("Other\n")
      File.write(File.join(project.dir, "Rutofile"), "# @group Dev\nbuild:\n  log body\nbad header")
      project.run("--complete", "--group", "").output.should be_empty
      project.calls.should be_empty
    end
  end

  it "completes graph formats, tasks and compatible modifiers" do
    Project.open(Project::EXAMPLE) do |project|
      project.run("--complete", "--graph", "build", "--format", "").output.lines.should eq(%w[mermaid dot html])
      project.run("--complete", "--format=h").output.should eq("--format=html\n")
      project.run("--complete", "--format=dot", "--g").output.should eq("--graph\n")
      project.run("--complete", "--graph", "--format", "dot", "bu").output.should eq("build\n")
      project.run("--complete", "--graph", "--all", "--u").output.should be_empty
      project.run("--complete", "--tree", "--format=").output.should be_empty
      project.run("--complete", "--graph", "--format=dot", "--format=").output.should be_empty
      project.run("--complete", "--graph", "--format=bad", "").output.should be_empty
    end
  end

  it "generates a script for each supported shell outside a project" do
    Project.open do |project|
      %w[bash zsh fish].each do |name|
        result = project.run("--completions", name)
        result.code.should eq(0)
        result.output.should contain("ruto --complete")
      end
      result = project.run("--completions", "unknown")
      result.code.should eq(2)
      result.error.should contain("bash, zsh, or fish")
    end
  end

  it "completes prefixes, conditions and custom files without interpreting a task as a request to run" do
    Project.open(Project::EXAMPLE) do |project|
      project.tool("docker")
      File.write(File.join(project.dir, "custom file"), "ship [tool]:\n  docker ship")
      project.run("--complete", "b").output.lines.should eq(["build"])
      project.run("--complete", "--show", "b").output.lines.should eq(["build"])
      project.run("--complete", "--do").output.lines.should eq(["--doctor"])
      project.run("--complete", "--using", "").output.lines.should eq(%w[crystal shards docker])
      project.run("--complete", "--using", "crystal", "").output.lines.should eq(%w[fmt build test])
      project.run("--complete", "-f", "custom file", "sh").output.lines.should eq(["ship"])
      project.run("--complete", "--file=custom file", "--using", "t").output.lines.should eq(["tool"])
      project.run("--complete", "--completions", "z").output.lines.should eq(["zsh"])
      project.run("--complete", "build", "--", "b").output.should be_empty
      project.run("--complete", "--file", "missing", "").error.should be_empty
      project.calls.should be_empty
    end
  end

  it "accepts inline values and offers comma-separated tools only for simulations" do
    Project.open(Project::EXAMPLE) do |project|
      project.run("--complete", "--using", "crystal,").output.should be_empty
      project.run("--complete", "--using=cr").output.lines.should eq(["--using=crystal"])
      project.run("--complete", "--using=crystal", "").output.lines.should eq(%w[fmt build test])
      project.run("--complete", "--tools=crystal,d").output.lines.should eq(["--tools=crystal,docker"])
      project.run("--complete", "--without", "docker,c").output.lines.should eq(["docker,crystal"])
      project.calls.should be_empty
    end
  end

  it "keeps list spacing and excludes tools already named across repeated --without options" do
    Project.open("run [cc, clang, sh]:\n  :\nother [bash, cc]:\n  :") do |project|
      project.run("--complete", "--without", "cc", "--without=sh", "--without", "").output.lines.should eq(%w[clang bash])
      project.run("--complete", "--without=sh, cc", "--without=clang, ").output.should eq("--without=clang, bash\n")
      project.run("--complete", "--tools", "cc, cl").output.should eq("cc, clang\n")
      project.run("--complete", "--tools=cc", "--tools", "").output.should be_empty
      project.run("--complete", "--tools", "sh", "--tools=").output.should be_empty
      project.run("--complete", "run", "--using", "").output.lines.should eq(%w[cc clang sh])
    end
  end

  it "intersects repeated tool menus in first-seen order across named targets" do
    Project.open("a [x, z]:\n  :\nb [y, z, x]:\n  :\na [y, x]:\n  :\nc:\n  :") do |project|
      project.run("--complete", "b", "a", "--using", "").output.lines.should eq(%w[x z y])
      project.run("--complete", "a", "c", "--using", "").output.should be_empty
      project.run("--complete", "a", "unknown", "--using", "").output.should be_empty
    end
  end

  it "completes only tools declared on every named target when --using comes last" do
    Project.open(Project::EXAMPLE) do |project|
      project.run("--complete", "build", "--using", "").output.lines.should eq(%w[crystal docker])
      project.run("--complete", "build", "test", "--using=").output.lines.should eq(["--using=crystal"])
      project.run("--complete", "release", "--using", "").output.should be_empty
      project.run("--complete", "--dry-run", "build", "--tools", "s").output.should eq("shards\n")
      project.run("--complete", "--tree", "test", "--using", "").output.should eq("crystal\n")
      project.calls.should be_empty
    end
  end

  it "honors attached file names and excludes unrelated options and extra tasks" do
    Project.open(Project::EXAMPLE) do |project|
      File.write(File.join(project.dir, "Other"), "ship [zip]:\n  zip")
      project.run("--complete", "-fOther", "").output.lines.should eq(["ship"])
      %w[--list -l --fmt --lint --init --groups].each do |mode|
        project.run("--complete", mode, "").output.should be_empty
      end
      %w[--tree --graph --show --doctor --why --web].each do |mode|
        project.run("--complete", mode, "b").output.should eq("build\n")
        project.run("--complete", mode, "build", "").output.should be_empty
      end
      project.run("--complete", "--fmt", "--c").output.should eq("--check\n")
      project.run("--complete", "--list", "--j").output.should eq("--json\n")
      project.run("--complete", "--tree", "--all", "--u").output.should be_empty
      project.run("--complete", "--dry-run", "--tools", "cc", "--w").output.should be_empty
      project.run("--complete", "--dry-run", "--").output.should_not contain("--init")
      project.run("--complete", "-q", "--").output.lines.should eq(%w[--file --jobs --using --profile --watch])
      project.run("--complete", "--using", "cc", "--").output.should_not contain("--doctor")
      project.run("--complete", "--tools=cc", "--").output.should_not contain("--lint")
      project.run("--complete", "--json", "--").output.should_not contain("--tree")
      project.run("--complete", "--json", "--d").output.lines.should eq(%w[--dry-run --doctor])
      project.run("--complete", "--check", "").output.should be_empty
      project.run("--complete", "--verbose", "--q").output.should be_empty
      project.run("--complete", "build", "--", "--").output.should be_empty
      project.calls.should be_empty
    end
  end

  it "rejects malformed completed values but accepts an empty simulated toolchain" do
    Project.open("run [cc]:\n  log run") do |project|
      [
        %w[--why=run], %w[--dry-run=false], %w[--json=0], %w[--using=cc,ld],
        %w[--tools cc,,ld], %w[--without=cc,], %w[--group=], %w[--file=],
      ].each do |words|
        ["", "--"].each do |prefix|
          project.run(["--complete"] + words + [prefix]).output.should be_empty, words.inspect
        end
      end
      project.run("--complete", "--tools=", "--dry-run", "").output.should eq("run\n")
      project.run("--complete", "--tools", "cc,").output.should be_empty
      project.run("--complete", "--tools", "ld,,").output.should be_empty
      project.run("--complete", "--without=,c").output.should be_empty
      project.run("--complete", "--tools", "ld,").output.should eq("ld,cc\n")
    end
  end

  it "uses the file selected by combined short options" do
    Project.open("wrong:\n  :") do |project|
      File.write(File.join(project.dir, "Other"), "# @group Dev\nship:\n  :")
      project.run("--complete", "-qfOther", "").output.should eq("ship\n")
      project.run("--complete", "-qf", "Other", "").output.should eq("ship\n")
      project.run("--complete", "-lfOther", "--group", "").output.should eq("Dev\n")
      project.run("--complete", "-qfOther", "--verbose").output.should be_empty
    end
  end

  it "stops completing conflicting options regardless of how their values are written" do
    Project.open("build [cc]:\n  log build\ntest [ld]:\n  log test") do |project|
      project.tool("log")
      [
        %w[--using cc --using], %w[--using=cc --using=ld], %w[--using cc --using ld],
        %w[--tools=cc --tools=ld], %w[--group Dev --group=Test], %w[--without ld --tools=cc],
        %w[--json --why], %w[--dry-run --show], %w[--tree --all --using cc], %w[-q --verbose],
      ].each do |words|
        project.run(["--complete"] + words + [""]).output.should be_empty, words.inspect
      end
      project.run("--complete", "--using=cc", "--using=").output.should be_empty
      project.run("--complete", "--using=cc", "--using", "cc", "").output.should eq("build\n")
      project.run("--complete", "--json", "--using=cc", "--d").output.should eq("--dry-run\n")
      project.run("--complete", "build", "build", "--do").output.should be_empty
      project.run("--complete", "--all", "build", "").output.should be_empty
      project.run("--complete", "--lint", "--f").output.should eq("--file\n")
      project.run("--complete", "--init", "--f").output.should eq("--file\n")
      project.calls.should be_empty
    end
  end

  it "keeps explanations, diagnostic JSON and execution profiles in the right modes" do
    Project.open(Project::EXAMPLE) do |project|
      project.run("--complete", "--wh").output.should eq("--why\n")
      project.run("--complete", "--why", "build", "--using", "").output.lines.should eq(%w[crystal docker])
      project.run("--complete", "--why", "--").output.lines.should eq(%w[--file --using --tools --without])
      project.run("--complete", "--doctor", "build", "--j").output.should eq("--json\n")
      project.run("--complete", "--dry-run", "--p").output.should be_empty
      project.run("--complete", "--profile", "test", "b").output.should eq("build\n")
      project.run("--complete", "--profile", "--d").output.should be_empty
      project.run("--complete", "--profile", "--p").output.should be_empty
      project.calls.should be_empty
    end
  end

  it "keeps one field separator per described task and removes control characters" do
    Project.open("# 한글\t설명\e 끝\u0085ok\nrun:\n  :\nplain:\n  :") do |project|
      project.run("--complete-docs", "").output.should eq("run\t한글 설명  끝 ok\nplain\n")
      project.run("--complete", "").output.should eq("run\nplain\n")
    end
  end

  it "returns no partial task or tool suggestions for a malformed final body" do
    Project.open("first [cc]:\n  cc\nlast:\n  :\n  ? late") do |project|
      project.run("--complete-docs", "f").output.should be_empty
      project.run("--complete", "--using", "c").output.should be_empty
      project.run("--complete", "--tools", "").output.should be_empty
    end
  end

  it "preserves the first matching description and tool order across alternatives" do
    Project.open("go [a, b]:\n  :\n# Build\ngo [b, c]:\n  :\n# Run\ngo [c]:\n  :") do |project|
      project.run("--complete-docs", "--using", "c", "g").output.should eq("go\tBuild\n")
      project.run("--complete-docs", "--using", "a", "g").output.should eq("go\n")
      project.run("--complete", "--tools", "").output.lines.should eq(%w[a b c])
    end
  end

  # Exercise the installed shells without reading user profiles. For Zsh,
  # capture the words passed to the line editor's compadd builtin.
  if bash_path = Process.find_executable("bash")
    it "handles Bash splitting option values at the equals sign" do
      Project.open("# @group Dev tools\nbuild [docker]:\n  :\nbundle [cc]:\n  :") do |project|
        spec = <<-'BASH'
          eval "$(ruto --completions bash)"
          COMP_WORDS=(ruto --using = dock)
          COMP_CWORD=3
          _ruto
          printf '%s\n' "${COMPREPLY[@]}"
          COMP_WORDS=(ruto --using = docker b)
          COMP_CWORD=4
          _ruto
          printf '%s\n' "${COMPREPLY[@]}"
          COMP_WORDS=(ruto --group = Dev)
          COMP_CWORD=3
          _ruto
          printf '%s\n' "${COMPREPLY[@]}"
          BASH
        output = IO::Memory.new
        env = {"PATH" => "#{File.dirname(Project::BINARY)}:/usr/bin:/bin", "HOME" => project.dir}
        Process.run(bash_path, ["--noprofile", "--norc", "-c", spec], chdir: project.dir, env: env,
          clear_env: true, output: output, error: :inherit).success?.should be_true
        output.to_s.lines.should eq(["docker", "build", "Dev\\ tools"])
      end
    end
  end

  bash = <<-'BASH'
    eval "$(ruto --completions bash)"
    COMP_WORDS=(ruto --using dock)
    COMP_CWORD=2
    _ruto
    printf '%s\n' "${COMPREPLY[@]}"
    COMP_WORDS=(ruto --using docker b)
    COMP_CWORD=3
    _ruto
    printf '%s\n' "${COMPREPLY[@]}"
    COMP_WORDS=(ruto build -- -f d)
    COMP_CWORD=4
    _ruto
    printf '%s\n' "${COMPREPLY[@]}"
    BASH
  zsh = <<-'ZSH'
    compdef() { :; }
    compadd() { shift; printf '%s\n' "$@"; }
    source <(ruto --completions zsh)
    words=(ruto --using dock)
    CURRENT=3 PREFIX=dock _ruto
    words=(ruto --using docker b)
    CURRENT=4 PREFIX=b _ruto
    _files() { echo unexpected; }
    words=(ruto build -- -f d)
    CURRENT=5 PREFIX=d _ruto
    ZSH
  fish = <<-'FISH'
    ruto --completions fish | source
    complete -C 'ruto --using dock'
    complete -C 'ruto --using docker b'
    complete -C 'ruto build -- -f d'
    FISH
  {
    "bash" => ["--noprofile", "--norc", "-c", bash],
    "zsh"  => ["-f", "-c", zsh],
    "fish" => ["--no-config", "-c", fish],
  }.each do |name, args|
    next unless shell = Process.find_executable(name)

    it "offers tools and their tasks through the generated #{name} script" do
      Project.open("# @arg 2 debug|release\nbuild [sh]:\n  echo ran >ran\nbuild [docker]:\n  echo ran >ran\nbundle [cc]:\n  echo ran >ran") do |project|
        output = IO::Memory.new
        env = {"PATH" => "#{File.dirname(Project::BINARY)}:/usr/bin:/bin", "HOME" => project.dir, "LC_ALL" => "C"}
        status = Process.run(shell, args, env: env, clear_env: true, chdir: project.dir,
          output: output, error: :inherit)
        status.success?.should be_true
        output.to_s.lines.should eq(%w[docker build debug])
        File.exists?(File.join(project.dir, "ran")).should be_false
      end
    end
  end
end
