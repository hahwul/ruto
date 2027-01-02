require "./cli_helper"

describe "Dependency argument forwarding" do
  it "forwards literal arguments through aliases to shared checks and commands once" do
    Project.open(<<-'RUTO') do |project|
      package: clean local($@) remote($@)
          log package "$#"
      clean:
          log clean "$#"
      local: p($@)
      remote: prepare($@)
      # @alias p
      prepare:
          ? check "$#"
          log prepare "$#"
          printf '<%s>\n' "$@"
      RUTO
      project.tool("check", "exit 1")
      project.tool("log")
      args = ["package", "--", "sample one", "", "$(echo hi)"]
      plan = JSON.parse(project.run(%w[--dry-run --json] + args).output)["steps"].as_a
      plan.map(&.["name"].as_s).should eq(%w[clean prepare local remote package])
      plan.first["arguments"].as_a.should be_empty
      plan[1..].each { |step| step["arguments"].as_a.map(&.as_s).should eq(args[2..]) }
      plan[2]["forwarded_dependencies"][0].as_s.should eq("prepare")
      project.run("--show", "local").output.should contain("prepare($@)")
      project.run("--tree", "package").output.should contain("prepare (shared)")
      project.calls.should be_empty
      result = project.run(args)
      result.code.should eq(0)
      result.output.should eq("<sample one>\n<>\n<$(echo hi)>\n")
      project.calls.should eq(["log clean 0", "check 3", "log prepare 3", "log package 3"])
    end
  end

  it "rejects different argument lists before any work, including across targets" do
    Project.open("all: a($@) b\na: dep($@)\nb: dep\ndep:\n    ? log check\n    log body") do |project|
      project.tool("log")
      [%w[all], %w[--dry-run all], %w[b a], %w[dep a]].each do |prefix|
        result = project.run(prefix + %w[-- x])
        result.code.should eq(2)
        result.error.should contain("conflicting arguments for shared task 'dep'")
      end
      project.calls.should be_empty
      project.run("all").code.should eq(0)
      project.calls.should eq(["log check"])
    end
  end

  it "ignores rejected paths and preserves the explicit final target rule" do
    tasks = Ruto::Parser.parse("pkg: dep unavailable\npkg: dep($@)\nunavailable [cc]:\n  :\nother: pkg\ndep:\n  :")
    steps = Ruto::Resolver.new(tasks, nil).resolve(%w[other pkg], arguments: ["x"]).steps
    steps.map(&.arguments).should eq([["x"], ["x"], nil])
  end

  it "preserves alias spelling and checks the dependency name" do
    Project.open("pkg :p($@)\n# @alias p\nprep:\n  :") do |project|
      project.run("--fmt").code.should eq(0)
      File.read_lines(File.join(project.dir, "Rutofile")).first.should eq("pkg: p($@)")
      project.run("--fmt", "--check").code.should eq(0)
      project.run("--lint").code.should eq(0)
    end
    expect_raises(Ruto::Error, "invalid dependency") { Ruto::Parser.parse("go: ($@)") }
    expect_raises(Ruto::Error, "invalid dependency") { Ruto::Parser.parse("go: foo($1)") }
  end
end
