require "./cli_helper"

describe "Shell syntax preflight" do
  it "stops before earlier targets and prerequisites for a malformed check or command" do
    ["? if true; then", "echo 'open"].each do |line|
      Project.open("prep:\n    ? log check\n    log prep\ndemo: prep\n    #{line}\n    log body\n") do |project|
        project.tool("log")
        [%w[prep demo], %w[--quiet demo], %w[--lint --check-shell]].each do |args|
          result = project.run(args)
          result.code.should eq(2)
          result.error.should contain("Rutofile:5: shell syntax check failed")
          result.error.should contain("'demo'")
          result.output.should be_empty
        end
        project.run("--lint").code.should eq(0)
        project.run("--dry-run", "--json", "demo").code.should eq(0)
        project.calls.should be_empty
      end
    end
  end

  it "parses each line independently, including commands behind successful checks" do
    Project.open("run:\n    ? log check\n    if true; then\n    log body\n    fi\n") do |project|
      project.tool("log")
      project.run("run").error.should contain("Rutofile:3: shell syntax check failed")
      project.calls.should be_empty
    end
  end

  it "checks only chosen routes during execution and preserves normal nonzero checks" do
    Project.open("run [missing]:\n    if true; then\nrun:\n    ? exit 2\n    log body\n") do |project|
      project.tool("log")
      project.run("--check-shell", "run").code.should eq(2)
      project.run("--lint", "--check-shell").error.should contain("Rutofile:2:")
      project.run("--complete", "--lint", "--ch").output.should eq("--check-shell\n")
      project.calls.should be_empty
      project.run("run").code.should eq(0)
      project.calls.should eq(["log body"])
    end
  end

  it "never expands commands, redirects output or consumes input in parse-only mode" do
    Project.open("run:\n    ? log check\n    echo $(log nested) > marker\n    read -r line\n") do |project|
      project.tool("log")
      project.run("--lint", "--check-shell").code.should eq(0)
      project.calls.should be_empty
      File.exists?(File.join(project.dir, "marker")).should be_false
    end
  end
end
