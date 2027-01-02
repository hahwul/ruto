require "./cli_helper"

describe "Shell continuations" do
  it "rejects a continuation in every mode before starting any shell" do
    Project.open("demo:\n    first\n    second \\\n        third\n") do |project|
      project.tool("first")
      [%w[--lint], %w[--fmt --check], %w[--fmt], %w[--dry-run --json demo], %w[demo]].each do |args|
        result = project.run(args)
        result.code.should eq(2)
        result.error.should contain("Rutofile:3: unsupported shell line continuation")
        result.error.should contain("single line or an external script")
      end
      project.calls.should be_empty
    end
  end

  it "recognizes unescaped backslashes on checks and commands" do
    ["? test -e file", "echo a#b", "echo $#", "echo 'a # b'", "echo \\#"].each do |text|
      expect_raises(Ruto::Error, "continuation") do
        Ruto::Parser.parse("run:\r\n    #{text} \\\r\n    more\r\n")
      end
    end
  end

  it "rejects an odd run of backslashes before a same-indent argument" do
    [1, 3].each do |count|
      expect_raises(Ruto::Error, "Rutofile:2: unsupported shell line continuation") do
        Ruto::Parser.parse("demo:\n    printf '%s' #{"\\" * count}\n    'hello world'\n")
      end
    end
  end

  it "recognizes continuations after nested quotes and substitutions" do
    [%q{echo "$(printf "a # b")"}, %q{echo "$(echo "$(printf " # ")")"}, %q{echo $(printf ") #")}, %q{echo "a $(echo "b # c") d"}].each do |text|
      expect_raises(Ruto::Error, "continuation") do
        Ruto::Parser.parse("run:\n    #{text} \\\n    more\n")
      end
    end
  end

  it "rejects here-documents before any intended input can become a command" do
    ["cat <<EOF", "?cat<<-'EOF'", "cat 0<<\"EOF\"", %q{echo "$(cat <<EOF)"}].each do |line|
      Project.open("prep:\n    log first\nrun: prep\n    #{line}\n    log input\n    EOF\n") do |project|
        project.tool("log")
        [%w[--lint], %w[--lint --check-shell], %w[--fmt --check], %w[--dry-run run], %w[run]].each do |args|
          result = project.run(args)
          result.code.should eq(2)
          result.error.should contain("Rutofile:4: unsupported shell here-document")
        end
        project.calls.should be_empty
      end
    end
  end

  it "preserves quoted text, escaped delimiters, comments, here-strings and arithmetic shifts" do
    [%q{echo '<<EOF'}, %q{echo "$(printf "<<x")"}, %q{echo \<<file}, "echo x # <<y", "cat <<<word",
     "echo $((1 << 2))", "echo $(((1 + 2) << 3))", "echo ${value:-<<}"].each do |text|
      task = Ruto::Parser.parse("run:\n    #{text}\n").first
      task.commands.first.text.should eq(text)
    end
  end

  it "preserves literal backslashes, escaped pairs and shell comments" do
    ["echo '\\'", "echo \"\\\\\"", "echo \\\\", "echo \\ ", "echo ok # \\", "echo ok;# \\"].each do |text|
      task = Ruto::Parser.parse("run:\n    #{text}\n").first
      task.commands.first.text.should eq(text)
    end
  end
end
