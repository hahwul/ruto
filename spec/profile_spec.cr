require "./cli_helper"

describe Ruto::Profile do
  it "scales the bars to the longest step, aligns names and labels outcomes" do
    output = IO::Memory.new
    profile = Ruto::Profile.new
    profile.record("deps", 10.microseconds, :skipped)
    profile.record("build", 2.seconds, :completed)
    profile.record("test", 1.second, :failed)
    profile.report(output, Ruto::Style.new(output), 3.seconds)
    lines = output.to_s.lines
    lines[0].should eq("ruto │ Profile")
    lines[1].should match(/deps\s+0\.01 ms  ▏  skipped/)
    lines[2].should match(/build\s+2\.00 s  █{18}$/)
    lines[3].should match(/test\s+1\.00 s  █{9}  failed/)
    lines[4].should match(/Total\s+3\.00 s$/)
  end

  it "keeps sub-millisecond rounding and padding consistent across the display threshold" do
    profile = Ruto::Profile.new
    output = IO::Memory.new
    times = [0, 4999, 5000, 5001, 12000]
    times.each { |ns| profile.record("build", ns.nanoseconds, :completed) }
    profile.report(output, Ruto::Style.new(output), 1.millisecond)
    lines = output.to_s.lines
    times.each_with_index do |ns, i|
      duration = Ruto::Style.duration(ns.nanoseconds.total_milliseconds).rjust(10)
      lines[i + 1].should start_with("  build  #{duration}")
    end
  end

  it "writes every step once across report buffers, followed by the total" do
    profile = Ruto::Profile.new
    2000.times { |i| profile.record("step#{i}", 1.millisecond, :completed) }
    output = IO::Memory.new
    profile.report(output, Ruto::Style.new(output), 2.seconds)
    lines = output.to_s.lines
    lines.shift.should eq("ruto │ Profile")
    lines.pop.should match(/Total\s+2\.00 s$/)
    lines.map(&.split.first).should eq(Array.new(2000) { |i| "step#{i}" })
  end

  it "handles an empty plan and a clock with no measurable elapsed time" do
    profile = Ruto::Profile.new
    output = IO::Memory.new
    profile.report(output, Ruto::Style.new(output), Time::Span.zero)
    profile.record("group", Time::Span.zero, :completed)
    profile.report(output, Ruto::Style.new(output), Time::Span.zero)
    output.to_s.lines.count(&.includes?("Total")).should eq(2)
    output.to_s.should match(/group\s+0\.00 ms\n/)
  end
end

describe "ruto --profile" do
  it "keeps stdout intact and measures a shared, skipped prerequisite only once" do
    Project.open(<<-RUTO) do |project|
      first: deps
          echo hello
      last: deps
          echo "$1"
      deps:
          ? log check
          log unexpected
      RUTO
      project.tool("log")
      result = project.run("-q", "--profile", "first", "last", "--", "hello world")
      result.code.should eq(0)
      result.output.should eq("hello\nhello world\n")
      result.error.should start_with("\nruto │ Profile\n")
      result.error.lines.skip(2).map(&.split.first).should eq(%w[deps first last Total])
      result.error.lines[2].should contain("skipped")
      result.error.should_not contain("hello world")
      result.error.should_not contain("\e[")
      project.calls.should eq(["log check"])
    end
  end

  it "includes the failed step and stops without retries or unstarted tasks" do
    Project.open("done:\n  echo done\nbuild [cc]: done\n  ? false\n  cc\nbuild [docker]:\n  docker\nlater:\n  docker later") do |project|
      project.tool("cc", "exit 17")
      project.tool("docker")
      result = project.run("--profile", "build", "later")
      result.code.should eq(17)
      result.output.should eq("done\n")
      result.error.should contain("ruto │ Failed    build [cc] (exit 17)")
      report = result.error.partition("ruto │ Profile\n").last
      report.lines.map(&.split.first).should eq(%w[done build Total])
      report.lines[1].should end_with("failed")
      project.calls.should eq(["cc"])
    end
  end

  it "respects a forced route and verbose output without running a second time" do
    Project.open("run [cc]:\n  cc\nrun [docker]:\n  docker") do |project|
      project.tool("cc")
      project.tool("docker")
      result = project.run("--verbose", "--using", "docker", "--profile", "run")
      result.code.should eq(0)
      result.error.should contain("forced by --using docker")
      result.error.should contain("ruto │ Profile")
      result.error.should_not contain("Finished")
      project.calls.should eq(["docker"])
      failure = project.run("--profile", "undefined")
      failure.code.should eq(2)
      failure.error.should_not contain("ruto │ Profile")
    end
  end

  it "rejects incompatible report modes before running any task" do
    Project.open("test:\n  log test") do |project|
      project.tool("log")
      [
        %w[--profile], %w[--why], %w[--why test test], %w[--why test -- arg],
        %w[--why --dry-run test], %w[--why --json test], %w[--profile --why test],
        %w[--profile --dry-run test], %w[--profile --json test], %w[--profile --doctor test],
        %w[--profile --tools log test], %w[--doctor --json --using log test],
      ].each do |args|
        result = project.run(args)
        result.code.should eq(2)
        result.output.should be_empty
        result.error.should start_with(args.includes?("--json") ? "ruto: " : "ruto │ Error     ")
      end
      project.calls.should be_empty
    end
  end
end
