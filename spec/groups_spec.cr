require "./cli_helper"

describe "Rutofile groups" do
  it "separates annotations from descriptions and scopes them to the next header" do
    source = <<-RUTO
      # @group Ignored

      # A description.
      # @group Dev tools
      # Another line.
      # @group 개발
      # @group Dev tools
      run [cc]:
          # @group In a body
          echo '# @group Just text'
      # @grouping stays literal
      run:
          echo fallback
      next: run
      RUTO
    tasks = Ruto::Parser.parse(source)
    tasks[0].doc.should eq("A description. Another line.")
    tasks[0].commands.first.text.should eq("echo '# @group Just text'")
    tasks[1].doc.should eq("@grouping stays literal")
    tasks[1].groups.should be_nil
    tasks[2].groups.should be_nil
    list = Ruto::Parser.listing(source)
    list.groups.to_a.should eq(["Dev tools", "개발"])
    list.groups_for("run").should eq(["Dev tools", "개발"])
    list.groups_for("next").should be_empty
    list.candidates.should be_empty
  end

  it "merges repeated and additional labels without changing other tasks in the group" do
    list = Ruto::Parser.listing(<<-RUTO)
      # @group Build
      # @group Build
      one:
        :
      # @group Build
      two:
        :
      # @group Build
      one:
        :
      # @group Test
      # @group Build
      # @group Ship
      one:
        :
      RUTO
    list.groups_for("one").should eq(%w[Build Test Ship])
    list.groups_for("two").should eq(["Build"])
    list.member?("two", "B").should be_false
    list.member?("two", "Test").should be_false
    list.member?("two", "Build").should be_true
    list.each_section("Build") { |_, names| names.should eq(%w[one two]) }
  end

  it "orders sections by first label and tasks by first declaration across routes" do
    Project.open(<<-RUTO) do |project|
      build [cc]:
        log local
      # Unrelated.
      hello:
        log hello
      # @group Quality
      # Test it.
      test:
        log test
      # @group Development
      # @group Quality
      # Build it.
      build [docker]:
        ? log check
        log docker
      # @group Development
      build:
        log fallback
      RUTO
      project.tool("log")
      expected = <<-OUTPUT
        hello  Unrelated.

        [Quality]
          build  Build it.
          test   Test it.

        [Development]
          build  Build it.
        OUTPUT
      project.run.output.should eq(expected + "\n")
      project.run("--list").output.should eq(expected + "\n")
      project.run("-l").output.should eq(expected + "\n")
      project.run("--groups").output.should eq("Quality\nDevelopment\n")
      project.run("--group", "Development").output.should eq("[Development]\n  build  Build it.\n")
      project.run("--list", "--group=Quality").output.should eq("[Quality]\n  build  Build it.\n  test   Test it.\n")
      project.run("--group", "Quality", "-l").output.should eq(project.run("--group", "Quality").output)
      tasks = JSON.parse(project.run("--list", "--json").output).as_a
      tasks.map(&.["name"].as_s).should eq(%w[build hello test])
      tasks.first["groups"].as_a.map(&.as_s).should eq(%w[Development Quality])
      tasks[1]["groups"].as_a.should be_empty
      filtered = JSON.parse(project.run("--json", "--group", "Development").output).as_a
      filtered.should eq([tasks.first])
      filtered.first["candidates"].as_a.size.should eq(3)
      filtered.first["candidates"][1]["check"].as_s.should eq("log check")
      JSON.parse(project.run("--groups", "--json").output).as_a.map(&.as_s).should eq(%w[Quality Development])
      project.calls.should be_empty
      project.run("build").code.should eq(0)
      project.calls.should eq(["log fallback"])
    end
  end

  it "aligns short labels and leaves two spaces after oversized aliases" do
    other = "x" * 40
    Project.open("# Short\na:\n  :\n# @alias #{other}\n# Long\nb:\n  :\n# Last\nlast:\n  :") do |project|
      project.run.output.should eq("a     Short\nb (#{other})  Long\nlast  Last\n")
    end
  end

  it "leaves ungrouped projects flat and group inventories empty" do
    Project.open("one:\n  :\ntwo: one") do |project|
      project.run.output.should eq("one\ntwo\n")
      groups = project.run("--groups")
      groups.code.should eq(0)
      groups.output.should be_empty
      groups.error.should be_empty
      project.run("--groups", "--json").output.should eq("[]\n")
      project.run("--group", "none").code.should eq(2)
    end
  end

  it "keeps spaced names, project selection and descriptions through formatting" do
    Project.open("root:\n  :") do |project|
      file = "Other tasks"
      path = File.join(project.dir, file)
      File.write(path, "# @group Dev tools\n# Compile.\nmake[cc] :\n  cc")
      project.run("-f", file, "--fmt").code.should eq(0)
      File.read(path).should eq("# @group Dev tools\n# Compile.\nmake [cc]:\n    cc\n")
      project.run("-f", file, "--group", "Dev tools").output.should eq("[Dev tools]\n  make  Compile.\n")
      result = project.run("-f", file, "--group", "Dev tool", "--json")
      result.code.should eq(2)
      result.output.should be_empty
      result.error.should contain("Did you mean 'Dev tools'?")
      result.error.should contain("#{Process.quote(["ruto", "-f", file])} --groups")
    end
  end

  it "never treats a group selector as permission to execute tasks" do
    Project.open("# @group Dev\nrun:\n  ? log check\n  log body") do |project|
      project.tool("log")
      [%w[--group], ["--group", ""], %w[--group --list], %w[--group dev], %w[--group Dev run],
       %w[run --group Dev], %w[--group Dev --group Other], %w[--group Dev --groups],
       %w[--groups run], %w[--group Dev --dry-run run], %w[--group Dev --doctor],
       %w[--group Dev --using cc], %w[--group Dev -- arg]].each do |args|
        result = project.run(args)
        result.code.should eq(2), args.inspect
        result.output.should be_empty
        result.error.should_not be_empty
      end
      project.calls.should be_empty
    end
  end

  it "rejects malformed group names before printing or executing any task" do
    Project.open do |project|
      project.tool("log")
      ["", "-hidden", "bad\tname", "bad\e[31m"].each do |label|
        File.write(File.join(project.dir, "Rutofile"), "go:\n  log go\n# @group #{label}\nx:\n  :")
        [%w[go], %w[--groups], %w[--list], %w[--list --json], %w[--lint]].each do |args|
          result = project.run(args)
          result.code.should eq(2)
          result.output.should be_empty
          result.error.should contain("Rutofile:3: invalid group name")
          result.error.should contain("# @group Development")
        end
      end
      project.calls.should be_empty
    end
  end
end
