require "./spec_helper"

describe Ruto::Parser do
  it "accepts a task in two lines without a final newline" do
    tasks = Ruto::Parser.parse("fmt:\n    crystal tool format")
    tasks.size.should eq(1)
    task = tasks.first
    task.name.should eq("fmt")
    task.condition.should be_nil
    task.check.should be_nil
    task.dependencies.should be_empty
    task.commands.should eq([Ruto::Command.new("crystal tool format", "Rutofile:2")])
  end

  it "preserves declaration order, checks, and dependency order across comments" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      # Local build
      build [clang++]: get-deps gen_2  # a header comment
          # Check the existing artifact first.

          ? test -x app
          clang++ hello.cpp -o app
          ./app
      gen_2:
          echo generate
      build [docker]:
          docker compose run --rm build
      get-deps:
          echo fetch
      RUTO

    tasks.map(&.name).should eq(%w[build gen_2 build get-deps])
    tasks.map(&.condition).should eq(["clang++", nil, "docker", nil])
    tasks.first.dependencies.should eq(%w[get-deps gen_2])
    tasks.first.check.should eq(Ruto::Command.new("test -x app", "Rutofile:5"))
    tasks.first.commands.map(&.text).should eq(["clang++ hello.cpp -o app", "./app"])
    tasks[2].check.should be_nil
  end

  it "removes just the DSL prefix and CRLF, preserving shell text byte for byte" do
    shell = %q(printf '%s\n' "a  : # b" "$HOME" | grep '#' && echo \* # comment) + "  "
    tasks = Ruto::Parser.parse("run:\r\n\t?  #{shell}\r\n\t#{shell}\r\n")
    tasks.first.check.not_nil!.text.should eq(shell)
    tasks.first.commands.first.text.should eq(shell)
  end

  it "allows a task that just groups dependencies" do
    task = Ruto::Parser.parse("all: build test").first
    task.dependencies.should eq(%w[build test])
    task.commands.should be_empty
  end

  it "attaches only adjacent top-level comments to a declaration" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      # File notes

      # Compile the
      # local app.
      build [cc]:  # ignored
        # Body only
        cc app.c
      # Detached

      build:
        echo done
      test:
        echo test
      RUTO
    tasks.map(&.doc).should eq(["Compile the local app.", nil, nil])
  end

  it "allows different per-task indentation and shell arguments with colons" do
    tasks = Ruto::Parser.parse("first:\n  echo :\n  printf : word # note:\nnext:\n\t:\n\techo 'build: test'")
    tasks.first.commands.map(&.text).should eq(["echo :", "printf : word # note:"])
    tasks.last.commands.map(&.text).should eq([":", "echo 'build: test'"])
  end

  ["    echo too-deep", "\techo tab", " \techo both", " echo shallow"].each do |line|
    it "rejects inconsistent indentation on #{line.inspect}" do
      expect_raises(Ruto::Error, /Rutofile:3: inconsistent indentation at column/) do
        Ruto::Parser.parse("build:\n  ? check\n#{line}")
      end
    end
  end

  it "rejects a mixed prefix even on the first command" do
    expect_raises(Ruto::Error, /Rutofile:2: inconsistent indentation/) do
      Ruto::Parser.parse("run:\n\t echo hello")
    end
  end

  it "ignores blank lines and comment-only files" do
    Ruto::Parser.parse("\n# comment\n  # comment\n\t\n").should be_empty
  end

  it "accepts a UTF-8 BOM only at the start and preserves it in shell text" do
    source = "\uFEFFhello:\r\n    echo '\uFEFFhi'  \r\n"
    task = Ruto::Parser.parse(IO::Memory.new(source)).first
    task.name.should eq("hello")
    task.commands.should eq([Ruto::Command.new("echo '\uFEFFhi'  ", "Rutofile:2")])
    Ruto::Parser.listing(source).should eq({"hello" => nil})
  end

  it "uses identical diagnostics for listing and running invalid files" do
    source = "a:\n    echo ok\nb:\n    ? true\n"
    parsing = expect_raises(Ruto::Error) { Ruto::Parser.parse(source) }
    listing = expect_raises(Ruto::Error) { Ruto::Parser.listing(IO::Memory.new(source)) }
    listing.message.should eq(parsing.message)
    listing.message.to_s.should contain("Rutofile:3")
  end

  ["build", "foo bar:", "build []:", "x [a b]:", "x [a] [b]:", "x [./tool]:", "x [a:"].each do |header|
    it "rejects the header #{header.inspect} and shows the expected syntax" do
      error = expect_raises(Ruto::Error, /ProjectFile:2: invalid task header/) do
        Ruto::Parser.parse("# title\n#{header}\n    cmd", "ProjectFile")
      end
      error.message.to_s.should contain("name [executable]")
    end
  end

  {
    "  run"                     => "unexpected indentation",
    "build: dep1, dep2"         => "invalid dependency",
    "build:\n    ?"             => "missing check command",
    "build:\n    ? # empty"     => "missing check command",
    "build:\n    ? ok\n    ? x" => "only once",
    "build:\n    run\n    ? x"  => "before the first command",
    "build:\n  # empty"         => "no body",
    "build:\n  ? true"          => "no body",
    "build:\n  echo a\0b"       => "NUL",
  }.each do |source, problem|
    it "explains #{problem} in #{source.inspect}" do
      error = expect_raises(Ruto::Error) { Ruto::Parser.parse(source) }
      error.message.to_s.should contain(problem)
    end
  end
end
