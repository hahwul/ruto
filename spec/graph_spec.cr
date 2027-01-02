require "./cli_helper"

describe "dependency graph export" do
  it "links both parents to one shared prerequisite only when both need it" do
    source = <<-RUTO
      deps:
        echo prepare
      build [crystal]: deps
        echo build
      build [docker]:
        echo container
      test: deps
        echo test
      check: build test
      RUTO
    Project.open(source) do |project|
      both = project.run("--graph", "check", "--tools", "crystal,docker")
      both.code.should eq(0)
      both.error.should be_empty
      both.output.should start_with("flowchart TD\n")
      both.output.should eq(project.run("--tools=crystal,docker", "--format", "mermaid", "--graph", "check").output)
      both.output.should_not contain("docker")
      both.output.lines.count(&.includes?("n1_deps[")).should eq(1)
      both.output.should contain("n1_build --> n1_deps")
      both.output.should contain("n1_test --> n1_deps")

      docker = project.run("--graph", "check", "--tools=docker").output
      docker.should_not contain("crystal")
      docker.lines.select(&.ends_with?(" --> n1_deps")).should eq(["  n1_test --> n1_deps"])
      docker.should contain("build [docker]")
      full = project.run("--graph", "check", "--all", "--tools=docker").output
      full.should contain("'crystal' missing from simulated tools")
      full.should contain(":::blocked")
      full.lines.count(&.ends_with?(" --> n1_deps")).should eq(2)
      full.should contain("n1_check --> n1_build")
      full.should contain("n1_check --> n2_build")
      full.should contain("n1_build --> n1_deps")
      full.should_not contain("n2_build --> n1_deps")
    end
  end

  it "preserves candidate identities and omits cached steps from rejected routes" do
    source = <<-RUTO
      run [cc]: spare missing
      run [cc]:
        :
      run [cc]:
        :
      spare:
        :
      missing [ld]:
        :
      unrelated: unknown
      RUTO
    Project.open(source) do |project|
      selected = project.run("--graph", "run", "--tools=cc", "--using=cc", "--format=dot").output
      selected.should start_with("digraph ruto {")
      selected.should contain("run [cc] #2\\nselected")
      selected.should_not contain("spare")
      full = project.run("--graph", "run", "--tools=cc", "--all", "--format=dot").output
      full.should contain(selected.lines.find!(&.includes?("run [cc]")))
      full.should contain("run [cc] #1\\nblocked: blocked dependency 'missing'")
      full.should contain("run [cc] #3\\navailable")
      full.should contain("spare #1\\navailable")
      full.should_not contain("unrelated")
      ids = full.lines.select(&.includes?("[label=")).map(&.split.first)
      ids.uniq.size.should eq(5)
      full.lines.count(&.includes?(" -> ")).should eq(2)
      unavailable = project.run("--graph", "run", "--all", "--tools", "", "--format=dot")
      unavailable.code.should eq(0)
      unavailable.output.should_not contain("selected")
    end
  end

  it "uses the project directory and aliases without exposing or executing checks, bodies or arguments" do
    Project.open do |project|
      project.tool("log")
      File.write(File.join(project.path, "flag"), "")
      File.write(File.join(project.path, "Custom"), <<-RUTO)
        # @alias go
        release [file:flag]: end(secret-value)
          ? log check-secret
          log body-secret
        end [c++, file:src/main.c]:
          log missing-secret
        end:
          log default-secret
        RUTO
      Ruto::Graph::FORMATS.each do |format|
        args = %w[-f tools/Custom --graph go --all --without c++ --format] + [format]
        result = project.run(args)
        result.code.should eq(0)
        result.error.should be_empty
        result.output.should eq(project.run(args).output)
        result.output.should contain("release [file:flag]")
        result.output.should contain("end [c++, file:src/main.c]")
        result.output.should contain("excluded by --without")
        result.output.should_not contain("secret")
        result.output.should_not contain("Simulated")
        result.output.should_not contain("Custom")
      end
      project.run("-f", "tools/Custom", "--graph", "go").code.should eq(0)
      project.calls.should be_empty
    end
  end

  it "keeps identifiers distinct for diagram keywords and punctuation" do
    Project.open("end: a.b a-b a+b a_b a_46_b\na.b:\n  :\na-b:\n  :\na+b:\n  :\na_b:\n  :\na_46_b:\n  :") do |project|
      graph = project.run("--graph", "end").output
      ids = graph.lines.select(&.includes?(":::")).map(&.strip.partition('[').first)
      ids.uniq.size.should eq(6)
      ids.each { |id| id.should match(/\A[a-zA-Z][a-zA-Z0-9_]*\z/) }
    end
  end

  it "embeds an offline SVG with escaped labels and edges across multiple levels" do
    Project.open("root: mid leaf\nmid: leaf\nleaf [cc]:\n  :\nleaf:\n  :") do |project|
      html = project.run("--graph", "root", "--format", "html", "--all").output
      html.should start_with("<!doctype html>")
      html.should contain("<svg ")
      html.should contain("&#39;cc&#39; missing")
      html.should contain(%(class="blocked"))
      html.scan(/<g id=/).size.should eq(4)
      html.scan(/class="edge"/).size.should eq(5)
      html.should_not contain("<script")
      html.should_not contain("https:")
    end
  end

  it "validates all reachable branches only in full mode and leaves stdout clean on errors" do
    Project.open("run [cc]: broken\nrun:\n  :\nbroken: run\nunknown [cc]: typo\nblocked [cc]:\n  :") do |project|
      project.run("--graph", "run", "--tools=docker").code.should eq(0)
      [
        { %w[--all run], "circular dependency" },
        { %w[--all unknown], "undefined task 'typo'" },
        { %w[blocked], "no runnable candidate" },
        { %w[absent], "undefined task 'absent'" },
      ].each do |args, message|
        result = project.run(%w[--graph --format html --tools docker] + args)
        result.code.should eq(2)
        result.output.should be_empty
        result.error.should contain(message)
      end
    end
  end

  it "rejects incompatible actions, modifiers and unsupported formats before execution" do
    Project.open("run [log]:\n  log body") do |project|
      project.tool("log")
      [
        %w[--graph], %w[--graph run run], %w[--graph run --], %w[--graph run -- args],
        %w[--graph --all --using log run], %w[--graph run --tools log --without log],
        %w[--graph --tree run], %w[--graph run --dry-run], %w[--graph run --json],
        %w[--graph run -q], %w[--graph run --verbose], %w[--graph run --profile],
        %w[--format dot run], %w[--tree run --format html], %w[--graph run --format],
        %w[--graph run --format svg], %w[--graph run --format dot --format=html],
      ].each do |args|
        result = project.run(args)
        result.code.should eq(2), args.inspect
        result.output.should be_empty
        result.error.should_not be_empty
      end
      project.calls.should be_empty
    end
  end
end
