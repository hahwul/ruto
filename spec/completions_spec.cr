require "./cli_helper"

describe "shell completions" do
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
      project.run("--complete", "--using", "").output.lines.should eq(%w[shards crystal docker])
      project.run("--complete", "--using", "crystal", "").output.lines.should eq(%w[build test])
      project.run("--complete", "-f", "custom file", "sh").output.lines.should eq(["ship"])
      project.run("--complete", "--file=custom file", "--using", "t").output.lines.should eq(["tool"])
      project.run("--complete", "--completions", "z").output.lines.should eq(["zsh"])
      project.run("--complete", "build", "--", "b").output.should be_empty
      project.run("--complete", "--file", "missing", "").error.should be_empty
      project.calls.should be_empty
    end
  end

  # Exercise the installed shells without reading user profiles. For Zsh,
  # capture the words passed to the line editor's compadd builtin.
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
    BASH
  zsh = <<-'ZSH'
    compdef() { :; }
    compadd() { shift; printf '%s\n' "$@"; }
    source <(ruto --completions zsh)
    words=(ruto --using dock)
    CURRENT=3 PREFIX=dock _ruto
    words=(ruto --using docker b)
    CURRENT=4 PREFIX=b _ruto
    ZSH
  fish = <<-'FISH'
    ruto --completions fish | source
    complete -C 'ruto --using dock'
    complete -C 'ruto --using docker b'
    FISH
  {
    "bash" => ["--noprofile", "--norc", "-c", bash],
    "zsh"  => ["-f", "-c", zsh],
    "fish" => ["--no-config", "-c", fish],
  }.each do |name, args|
    next unless shell = Process.find_executable(name)

    it "offers tools and their tasks through the generated #{name} script" do
      Project.open("build [docker]:\n  echo ran >ran\nbundle [cc]:\n  echo ran >ran") do |project|
        output = IO::Memory.new
        env = {"PATH" => "#{File.dirname(Project::BINARY)}:/usr/bin:/bin", "HOME" => project.dir, "LC_ALL" => "C"}
        status = Process.run(shell, args, env: env, clear_env: true, chdir: project.dir,
          output: output, error: :inherit)
        status.success?.should be_true
        output.to_s.lines.should eq(%w[docker build])
        File.exists?(File.join(project.dir, "ran")).should be_false
      end
    end
  end
end
