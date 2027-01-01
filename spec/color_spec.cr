require "./spec_helper"

private class TerminalBuffer < IO::Memory
  def tty? : Bool
    true
  end
end

private def with_terminal(term = "xterm-256color", no_color : String? = nil, &)
  old_term = ENV["TERM"]?
  old_no_color = ENV["NO_COLOR"]?
  begin
    ENV["TERM"] = term
    ENV["NO_COLOR"] = no_color
    yield
  ensure
    ENV["TERM"] = old_term
    ENV["NO_COLOR"] = old_no_color
  end
end

describe "terminal colors" do
  it "distinguishes group headings from tasks and preserves colors when filtering" do
    with_temp_dir do |dir|
      path = File.join(dir, "Rutofile")
      groups = %w[Development Release Docs Editors Quality]
      source = String.build do |io|
        io.puts "plain:\n  :"
        groups.each_with_index { |group, i| io.puts "# @group #{group}\ntask#{i}:\n  :" }
      end
      File.write(path, source)
      render = ->(args : Array(String)) {
        output = TerminalBuffer.new
        Ruto::CLI.new(output, IO::Memory.new).run(["-f", path] + args).should eq(0)
        output.to_s
      }
      with_terminal do
        listing = render.call(%w[--list])
        names = render.call(%w[--groups]).lines
        colors = names.map { |line| line.match(/\A\e\[(\d+)/).not_nil![1] }
        colors.first(4).uniq.size.should eq(4)
        colors.last.should eq(colors.first)
        colors.should_not contain("36")
        groups.each_with_index do |group, i|
          heading = names[i].sub(group, "[#{group}]")
          listing.should contain(heading)
          section = render.call(["--group", group])
          section.lines.first.should eq(heading)
          section.lines.last.should match(/\A  \e\[36[0-9;]*mtask#{i}/)
        end
      end
      with_terminal(no_color: "1") do
        render.call(%w[--list]).should_not contain("\e[")
        render.call(%w[--groups]).lines.should eq(groups)
      end
    end
  end

  it "keeps JSON machine-readable on a color terminal, including simulation output" do
    with_terminal do
      with_temp_dir do |dir|
        path = File.join(dir, "Rutofile")
        File.write(path, "# @group Dev\nbuild [cc]:\n  echo build")
        [%w[--json --list], %w[--json --group Dev], %w[--json --groups], %w[--dry-run --json --tools cc build],
         %w[--doctor --json], %w[--json --doctor --tools cc build]].each do |args|
          terminal = TerminalBuffer.new
          Ruto::CLI.new(terminal, IO::Memory.new).run(["-f", path] + args).should eq(0)
          terminal.to_s.should_not contain("\e[")
          JSON.parse(terminal.to_s)
        end
      end
    end
  end

  it "keeps the same text and column alignment with or without ANSI styling" do
    with_terminal do
      with_temp_dir do |dir|
        File.write(File.join(dir, "Rutofile"), <<-RUTO)
          # @group Dev
          # Build a local artifact.
          build [ruto_missing_executable]:
            echo local
          build:
            ? test -f result
            echo fallback
          # Run the full suite.
          test-all: build
          RUTO
        Dir.cd(dir) do
          [[] of String, %w[-l], %w[--list], %w[--groups], %w[--group Dev], %w[--show build], %w[--doctor],
           %w[--dry-run build], %w[--why build], %w[--doctor build], %w[--tree test-all], %w[--tree --all test-all],
           %w[--why test-all --tools ruto_missing_executable], %w[--help], %w[--version], %w[--lint]].each do |args|
            terminal = TerminalBuffer.new
            pipe = IO::Memory.new
            Ruto::CLI.new(terminal, IO::Memory.new).run(args).should eq(0)
            Ruto::CLI.new(pipe, TerminalBuffer.new).run(args).should eq(0)
            terminal.to_s.should contain("\e[")
            pipe.to_s.should_not contain("\e[")
            terminal.to_s.gsub(/\e\[[0-9;]*m/, "").should eq(pipe.to_s)
          end
        end
      end
    end
  end

  it "uses the same brand, divider and task styles for route reports" do
    with_temp_dir do |dir|
      file = File.join(dir, "Rutofile")
      File.write(file, "run [cc]:\n  exit 99")
      [%w[--why run], %w[--show run], %w[--doctor run], %w[--dry-run run]].each do |flags|
        args = ["-f", file, "--tools", "cc"] + flags
        color = TerminalBuffer.new
        plain = TerminalBuffer.new
        with_terminal { Ruto::CLI.new(color, IO::Memory.new).run(args).should eq(0) }
        with_terminal(no_color: "1") { Ruto::CLI.new(plain, IO::Memory.new).run(args).should eq(0) }
        color.to_s.should contain("\e[38;2;255;121;73;1mruto")
        color.to_s.should contain("\e[2m│")
        color.to_s.should contain("\e[1mrun")
        color.to_s.should contain("\e[36m[cc]")
        subtitle = "\n       Simulated tools: cc\n"
        subtitle += "       Working directory: #{File.realpath(dir)}\n" if flags.includes?("--dry-run")
        plain.to_s.should contain(subtitle + "\n")
        plain.to_s.lines.count(&.starts_with?("ruto │")).should eq(1)
        color.to_s.gsub(/\e\[[0-9;]*m/, "").should eq(plain.to_s)
      end
    end
  end

  it "enables error colors independently of stdout" do
    with_terminal do
      terminal = TerminalBuffer.new
      pipe = IO::Memory.new
      Ruto::CLI.new(IO::Memory.new, terminal).run(["--invalid"]).should eq(2)
      Ruto::CLI.new(TerminalBuffer.new, pipe).run(["--invalid"]).should eq(2)
      terminal.to_s.should contain("\e[31")
      pipe.to_s.should_not contain("\e[")
      terminal.to_s.gsub(/\e\[[0-9;]*m/, "").should eq(pipe.to_s)
    end
  end

  it "colors execution routes on terminal stderr even when stdout is piped" do
    with_terminal do
      with_temp_dir do |dir|
        path = File.join(dir, "Rutofile")
        File.write(path, "run [file:Rutofile]:\n  :")
        terminal = TerminalBuffer.new
        Ruto::CLI.new(IO::Memory.new, terminal).run(["-f", path, "--verbose", "run"]).should eq(0)
        terminal.to_s.should contain("\e[38;2;255;121;73;1mruto")
        terminal.to_s.should contain("\e[2m│")
        terminal.to_s.should contain("\e[1mrun\e[22m \e[36m[file:Rutofile]")
        terminal.to_s.should contain("\e[32mFinished")
      end
    end
  end

  it "colors state checks and command failures without changing the exit status" do
    with_terminal do
      tasks = Ruto::Parser.parse("skip:\n  ? true\n  exit 1\nrun: skip\n  ? false\n  exit 17")
      plan = Ruto::Resolver.new(tasks).resolve("run")
      log = TerminalBuffer.new
      Ruto::Executor.run(plan, log).should eq(17)
      log.to_s.should match(/\e\[36[0-9;]*mChecking/)
      log.to_s.should contain("\e[33mSkipped")
      log.to_s.should match(/\e\[36[0-9;]*mRunning/)
      log.to_s.should match(/\e\[31[0-9;]*mFailed/)
      plain = IO::Memory.new
      Ruto::Executor.run(plan, plain).should eq(17)
      log.to_s.gsub(/\e\[[0-9;]*m/, "").should eq(plain.to_s)
    end
  end

  it "respects TERM=dumb and nonempty NO_COLOR on both streams" do
    [{"dumb", nil}, {"xterm-256color", "1"}, {"xterm", "0"}].each do |term, no_color|
      with_terminal(term, no_color) do
        output = TerminalBuffer.new
        error = TerminalBuffer.new
        Ruto::CLI.new(output, error).run(["--version"]).should eq(0)
        Ruto::CLI.new(output, error).run(["--invalid"]).should eq(2)
        output.to_s.should_not contain("\e[")
        error.to_s.should_not contain("\e[")
      end
    end
  end

  it "never colors shell completion scripts even on a terminal" do
    with_terminal do
      Ruto::Completions::SHELLS.each do |shell|
        output = TerminalBuffer.new
        Ruto::CLI.new(output, IO::Memory.new).run(["--completions", shell]).should eq(0)
        output.to_s.should eq(Ruto::Completions.script(shell) + "\n")
      end
    end
  end
end
