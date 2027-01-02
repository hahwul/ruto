require "./cli_helper"

describe "Private tasks" do
  it "hides all routes, aliases and private groups even with a late annotation" do
    Project.open(<<-RUTO) do |project|
      # @alias p
      # @group Internal
      prep [cc]:
          :
      # @private
      # @group Dev
      # @alias prepare
      # Prepare files.
      prep:
          log prep
      # @group Dev
      run: p
      # @private

      _visible:
          :

      RUTO
      project.tool("log")
      project.run.output.should eq("_visible\n\n[Dev]\n  run\n")
      project.run("--list", "--group", "Dev").output.should eq("[Dev]\n  run\n")
      project.run("--groups").output.should eq("Dev\n")
      project.run("--complete", "--group", "").output.should eq("Dev\n")
      project.run("--complete", "").output.lines.should eq(%w[run _visible])
      project.run("--complete-docs", "p").output.should be_empty
      project.run("--complete", "--using", "cc", "").output.should be_empty
      list = JSON.parse(project.run("--json", "--list").output).as_a
      list.map(&.["name"].as_s).should eq(%w[run _visible])
      list.first["candidates"][0]["dependencies"][0].as_s.should eq("prep")
      [%w[--tree run], %w[--tree --all run], %w[--dry-run run], %w[--doctor]].each do |args|
        project.run(args).output.should contain("prep")
      end
      show = project.run("--show", "prepare").output
      show.should contain("Prepare files.")
      show.should_not contain("@private")
      project.run("--fmt", "--check").code.should eq(0)
      project.run("run", "prepare").code.should eq(0)
      project.calls.should eq(["log prep"])
    end
  end

  it "distinguishes private-only projects from empty ones and still lints them" do
    Project.open("# @private\nhelper: missing") do |project|
      project.run.error.should be_empty
      project.run.output.should be_empty
      project.run("--list", "--json").output.should eq("[]\n")
      project.run("--lint").error.should contain("missing")
    end
    expect_raises(Ruto::Error, "without a value") { Ruto::Parser.parse("# @private yes\nrun:\n  :") }
  end
end
