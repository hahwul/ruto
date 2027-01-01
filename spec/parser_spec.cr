require "./spec_helper"

private class SinglePassSource < IO::Memory
  def rewind : self
    raise "unexpected second pass"
  end
end

private class HeaderObserver
  getter descriptions = [] of String?

  def line(raw, line, width, header = nil)
    @descriptions << header.doc if header
  end
end

describe Ruto::Parser do
  it "retains every route for an early alias in one pass" do
    source = SinglePassSource.new("prep:\n  :\n# @alias b\nbuild [cc]: prep\n  ? check\n  cc app\nbuild:\n  echo fallback")
    tasks = Ruto::Parser.parse(source, include_commands: "b")
    tasks.first.commands.should be_empty
    tasks[1].check.not_nil!.text.should eq("check")
    tasks[1].commands.first.text.should eq("cc app")
    tasks[2].commands.first.text.should eq("echo fallback")
  end

  it "recovers earlier bodies when a repeated alias first appears on a later route" do
    source = "build [cc]:\n  cc app\n# @alias b\nbuild [ld]:\n  ld app\n# @alias b\nbuild:\n  :"
    tasks = Ruto::Parser.parse(IO::Memory.new(source), include_commands: "b")
    tasks.map(&.commands.first.text).should eq(["cc app", "ld app", ":"])
  end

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

  it "renders header and check locations only from their original source lines" do
    task = Ruto::Parser.parse("\n# note\nrun:\n  # body\n  ? ok\n  :", "team:build").first
    task.location.should eq("team:build:3")
    task.check.not_nil!.location.should eq("team:build:5")
    task.description.should eq("run (team:build:3)")
    Ruto::Task.new("x", [] of String, [] of String, "custom").location.should eq("custom")
  end

  it "retains exact command locations across skipped lines and copies" do
    source = "build:\n  :\n" + "  # comment\n" * 1000 + "  exit 17\n"
    command = Ruto::Parser.parse(IO::Memory.new(source), "team:build").first.commands.last
    expected = Ruto::Command.new("exit 17", "team:build:1003")
    command.location.should eq(expected.location)
    command.clone.should eq(expected)
    command.hash.should eq(expected.hash)
    command.copy_with(text: "exit 1").location.should eq(expected.location)
    command.copy_with(location: "new:2").location.should eq("new:2")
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

  it "applies the same naming rules to plain and annotated headers" do
    %w[go 1.2 _test clang++ run-local].each do |name|
      tasks = Ruto::Parser.parse("#{name}:\n  :\n#{name} [sh]:\n  :\n#{name} : # note:\n  :")
      tasks.map(&.name).should eq([name, name, name])
      tasks.map(&.condition).should eq([nil, "sh", nil])
    end
    %w[+bad -bad .bad a/b bad:dep 개발].each do |name|
      expect_raises(Ruto::Error) { Ruto::Parser.parse("#{name}:\n  :") }
    end
  end

  it "uses the same ASCII name alphabet for the first and later bytes as headers" do
    128.times do |byte|
      char = byte.chr
      [char.to_s, "x#{char}"].each do |name|
        Ruto::Parser.valid_name?(name).should eq(/\A[A-Za-z0-9_][A-Za-z0-9_.+-]*\z/.matches?(name))
      end
    end
    ["", "ccé", "한글", "sh\xFF"].each { |name| Ruto::Parser.valid_name?(name).should be_false }
  end

  it "separates condition colons, dependency errors and shell colons" do
    task = Ruto::Parser.parse("x\t[os:linux, file:d/x]\t : next# : [\n  echo : next\n  a: [x]").first
    task.conditions.should eq(%w[os:linux file:d/x])
    task.dependencies.should eq(["next"])
    task.commands.map(&.text).should eq(["echo : next", "a: [x]"])
    expect_raises(Ruto::Error, /invalid dependency/) { Ruto::Parser.parse("x: dep [foo]:") }
    ["x [[sh]:", "x [sh] other:", "x [sh] # :", "x ] [sh]:", "x [sh]]:"].each do |header|
      expect_raises(Ruto::Error, /invalid task header/) { Ruto::Parser.parse("#{header}\n  :") }
    end
  end

  it "stops dependency validation at the first invalid token in wide lines" do
    line = "run: valid bad/dep" + " other" * 50_000
    expect_raises(Ruto::Error, /invalid dependency 'bad\/dep'/) { Ruto::Parser.parse(line) }
    Ruto::Parser.parse("go:\n  #{line}").first.commands.first.text.should eq(line)
  end

  it "allows a task that just groups dependencies" do
    task = Ruto::Parser.parse("all: build test").first
    task.dependencies.should eq(%w[build test])
    task.commands.should be_empty
  end

  it "detects duplicates as small condition lists grow" do
    ["cc, cc", "os:macos, cc, ld, os:linux", "file:x, a, b, c, file:x", "a, b, c, d, e, e"].each do |list|
      expect_raises(Ruto::Error, /duplicate or conflicting/) { Ruto::Parser.parse("x [#{list}]:\n  :") }
    end
  end

  it "rejects late duplicates and OS conflicts across long lists of conditions" do
    tools = 2000.times.map { |i| "tool#{i}" }.join(", ")
    source = "run [os:linux, #{tools}, file:build.sh"
    task = Ruto::Parser.parse("#{source}]:\n  :").first
    task.tools.size.should eq(2000)
    task.tools.last.should eq("tool1999")
    task.files.should eq(["build.sh"])
    %w[tool0 os:macos file:build.sh].each do |duplicate|
      error = expect_raises(Ruto::Error) { Ruto::Parser.parse("#{source}, #{duplicate}]:\n  :") }
      error.message.to_s.should contain("duplicate or conflicting condition '#{duplicate}'")
    end
  end

  it "keeps descriptions by default for callers observing raw lines" do
    observer = HeaderObserver.new
    Ruto::Parser.each_task("# Build\nbuild:\n  :", "Tasks", include_commands: false, formatter: observer) do |task|
      task.doc.should eq("Build")
    end
    observer.descriptions.should eq(["Build"])
  end

  it "can discard descriptions while preserving annotations and validation" do
    source = ("# comment\n" * 5000) + "# @group Build\n# note @x\n# @alias b\nbuild:\n  :"
    task = Ruto::Parser.parse(source, include_docs: false).first
    task.doc.should be_nil
    task.groups.should eq(["Build"])
    task.aliases.should eq(["b"])
    expect_raises(Ruto::Error, /invalid alias/) do
      Ruto::Parser.parse("#{source}\n# @alias -", include_docs: false)
    end
  end

  it "trims padded annotations and comments with Unicode whitespace" do
    task = Ruto::Parser.parse("#\t @group\t  개발  \n# @alias  b\n#\u3000설명\u3000\nbuild:\n  :").first
    task.groups.should eq(["개발"])
    task.aliases.should eq(["b"])
    task.doc.should eq("설명")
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

  it "checks every indentation byte while ignoring mixed whitespace on comments" do
    input = "go:\n \t# note\n    :\n  \t :"
    expect_raises(Ruto::Error, /Rutofile:4: inconsistent indentation at column 5/) do
      Ruto::Parser.parse(input, include_commands: false)
    end
    Ruto::Parser.parse("go:\n  :\nnext:\n\t\t:").size.should eq(2)
  end

  it "ignores blank lines and comment-only files" do
    Ruto::Parser.parse("\n# comment\n  # comment\n\t\n").should be_empty
  end

  it "accepts a UTF-8 BOM only at the start and preserves it in shell text" do
    source = "\uFEFFhello:\r\n    echo '\uFEFFhi'  \r\n"
    task = Ruto::Parser.parse(IO::Memory.new(source)).first
    task.name.should eq("hello")
    task.commands.should eq([Ruto::Command.new("echo '\uFEFFhi'  ", "Rutofile:2")])
    Ruto::Parser.listing(source).descriptions.should eq({"hello" => nil})
  end

  it "uses identical diagnostics for listing and running invalid files" do
    source = "a:\n    echo ok\nb:\n    ? true\n"
    parsing = expect_raises(Ruto::Error) { Ruto::Parser.parse(source) }
    listing = expect_raises(Ruto::Error) { Ruto::Parser.listing(IO::Memory.new(source)) }
    listing.message.should eq(parsing.message)
    listing.message.to_s.should contain("Rutofile:3")
  end

  it "keeps all routes for a focused inspection and validates other bodies" do
    source = "run [cc]: prep\r\n\t? check\r\n\tcc app\r\nprep:\n  ? ok\n  echo 준비\nrun:\n  echo 😀  "
    tasks = Ruto::Parser.parse(IO::Memory.new(source), include_commands: "run")
    tasks.map(&.name).should eq(%w[run prep run])
    tasks.first.check.should eq(Ruto::Command.new("check", "Rutofile:2"))
    tasks.first.commands.should eq([Ruto::Command.new("cc app", "Rutofile:3")])
    tasks[1].check.should be_nil
    tasks[1].commands.should be_empty
    tasks.last.commands.should eq([Ruto::Command.new("echo 😀  ", "Rutofile:8")])

    ["  ? late", "  next [cc]: prep", " \twrong", "  bad\xFF"].each do |line|
      invalid = "#{source}\nother:\n  echo ok\n#{line}"
      full = expect_raises(Ruto::Error) { Ruto::Parser.parse(invalid) }
      focused = expect_raises(Ruto::Error) { Ruto::Parser.parse(invalid, include_commands: "run") }
      focused.message.should eq(full.message)
    end
  end

  it "keeps headers and validates every body without retaining commands for inspection" do
    source = "# Build\nbuild [cc]: prep\n  ? test -f app\n" + ("  cc main.c\n" * 1000) + "prep:\n  :"
    tasks = Ruto::Parser.parse(IO::Memory.new(source), "Tasks", include_commands: false)
    tasks.map(&.name).should eq(%w[build prep])
    tasks.first.description.should eq("build [cc] (Tasks:2)")
    tasks.first.doc.should eq("Build")
    tasks.first.dependencies.should eq(["prep"])
    tasks.first.check.should be_nil
    tasks.all?(&.commands.empty?).should be_true
    ["  ? late", "    wrong", "  bad\0byte", "  bad\xFF", "  next: prep",
     "next: prep\n  ? check", "next:\n  ? # missing", "next:\n  ? one\n  ? two"].each do |bad|
      invalid = "#{source}\n#{bad}"
      full = expect_raises(Ruto::Error) { Ruto::Parser.parse(invalid) }
      headers = expect_raises(Ruto::Error) { Ruto::Parser.listing(IO::Memory.new(invalid)) }
      headers.message.should eq(full.message)
    end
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
