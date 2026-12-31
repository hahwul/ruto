require "./cli_helper"

describe "ruto --why" do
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
      explained.output.should contain("build → docker")
      explained.output.should contain("✗ build [cc] (Rutofile:1) - requires deps")
      explained.output.should contain("↳ deps (Rutofile:7) - requires prepare")
      explained.output.should contain("↳ prepare [make] (Rutofile:8) - 'make' missing from simulated tools")
      explained.output.should contain("✓ build [docker] (Rutofile:3) - found docker (simulated)")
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
      result.output.should contain("all → unconditional")
      result.output.should contain("✗ base [cc] (Team tasks:4) - 'cc' excluded by --without")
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
      pinned.output.should contain("build → docker")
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
