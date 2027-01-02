require "./cli_helper"

describe "# @watch" do
  it "collects patterns per candidate without adding them to descriptions" do
    tasks = Ruto::Parser.parse(<<-'RUTO')
      # Run specs.
      # @watch src/**/*.cr spec/**/*.cr
      # @watch !src/generated/**
      test [crystal]:
          :
      test:
          :
      # @watch detached

      build:
          :
      RUTO
    tasks.first.doc.should eq("Run specs.")
    tasks.first.watch_patterns.should eq(%w[src/**/*.cr spec/**/*.cr !src/generated/**])
    tasks[1].watch_patterns.should be_nil
    tasks[2].watch_patterns.should be_nil
  end

  it "rejects missing, absolute and invalid patterns with the annotation location" do
    ["", "!", "/tmp/*", "../*", "src/../*.cr", "src/", "C:/src/*", "!./", "src/[abc"].each do |pattern|
      expect_raises(Ruto::Error, /Other:2: expected relative file patterns/) do
        Ruto::Parser.parse("# Test\n# @watch #{pattern}\ntest:\n    :", "Other", include_docs: false)
      end
    end
  end
end

private def with_watch(dir, args, &)
  child = Process.new(Project::BINARY, ["--watch"] + args, chdir: dir, input: :pipe, output: :pipe, error: :pipe)
  begin
    child.output.read_timeout = 5.seconds
    child.error.read_timeout = 5.seconds
    yield child
    child.signal(Signal::INT)
    child.output.gets_to_end.should be_empty
    diagnostic = child.error.gets_to_end
  rescue ex
    child.terminate unless child.terminated?
    raise ex
  ensure
    child.input.close
    status = child.wait
  end
  status.exit_code.should eq(130), "Expected exit 130, got #{status.description}\n#{diagnostic}"
end

describe "ruto --watch" do
  it "requires execution, completes compatible options and leaves ordinary runs alone" do
    Project.open("# @watch src/*.cr\nrun:\n    log run") do |project|
      project.tool("log")
      [
        %w[--watch], %w[--watch --dry-run run], %w[--watch --list], %w[--watch --lint],
        %w[--watch --graph run], %w[--watch --json run], %w[--watch --tools log run], %w[--watch=false run],
      ].each do |args|
        project.run(args).code.should eq(2)
      end
      project.run("--complete", "--wat").output.should eq("--watch\n")
      project.run("--complete", "--dry-run", "--wat").output.should be_empty
      project.run("--complete", "--watch", "--d").output.should be_empty
      project.run("--complete", "--watch", "r").output.should eq("run\n")
      project.calls.should be_empty
      project.run("run").code.should eq(0)
      project.calls.should eq(["log run"])
    end
  end

  {% unless flag?(:win32) %}
    it "coalesces edits during work, ignores unrelated files and recovers after a failed run" do
      Project.open(<<-'RUTO') do |project|
        # @watch src/**/*.cr !src/generated/**
        test:
            printf '<%s>\n' "$@" >>calls; echo start; read -r result; echo end >>calls; exit "$result"
        RUTO
        src = File.join(project.dir, "src")
        Dir.mkdir_p(File.join(src, "generated"))
        input = File.join(src, "main.cr")
        args = ["<--example>", "<reads a file>", "<>"]
        with_watch(project.dir, ["-q", "test", "--", "--example", "reads a file", ""]) do |child|
          child.output.gets.should eq("start")
          5.times do |i|
            File.write(input, "edit #{i}")
            sleep 40.milliseconds
          end
          sleep 400.milliseconds
          project.calls.should eq(args)
          child.input.puts "0"
          child.input.flush
          child.output.gets.should eq("start")
          project.calls.should eq(args + ["end"] + args)
          child.input.puts "7"
          child.input.flush
          child.error.gets.should eq("")
          child.error.gets.to_s.should contain("exit 7")
          File.write(File.join(src, "notes.txt"), "unrelated")
          File.write(File.join(src, "generated", "code.cr"), "output")
          sleep 600.milliseconds
          project.calls.should eq((args + ["end"]) * 2)
          File.write(input, "fixed")
          child.output.gets.should eq("start")
        end
        project.calls.should eq((args + ["end"]) * 2 + args)
      end
    end

    it "recovers a blocked plan, coalesces idle saves and starts a fresh profile each time" do
      Project.open("# @watch !calls !dist/**\nrun [file:ready]:\n    echo ran >>calls; echo done") do |project|
        with_watch(project.dir, ["-q", "--profile", "run"]) do |child|
          child.error.gets.to_s.should contain("Error")
          File.touch(File.join(project.dir, "ready"))
          2.times do |index|
            child.output.gets.should eq("done")
            while line = child.error.gets
              break if line.includes?("│ Profile")
            end
            child.error.gets.to_s.split.first.should eq("run")
            child.error.gets.to_s.split.first.should eq("Total")
            if index.zero?
              6.times do |i|
                File.write(File.join(project.dir, "source"), "edit #{i}")
                sleep 40.milliseconds
              end
            end
          end
          sleep 600.milliseconds
          project.calls.should eq(["ran", "ran"])
        end
      end
    end

    it "keeps the job limit and clears a parallel failure on the next run" do
      Project.open(<<-'RUTO') do |project|
        # @watch ready
        run:
            test -f ready || exit 7
            echo recovered
        RUTO
        with_watch(project.dir, ["-q", "--jobs", "2", "run"]) do |child|
          child.error.gets.to_s.should contain("exit 7")
          File.touch(File.join(project.dir, "ready"))
          child.output.gets.should eq("[run] recovered")
        end
      end
    end

    it "watches the default scope and detects replacements with identical size and time, renames and deletions" do
      Project.open("run:\n    echo ready") do |project|
        path = File.join(project.path, "input")
        File.write(path, "old")
        with_watch(project.dir, ["run"]) do |child|
          child.output.gets.should eq("ready")
          temp = File.join(project.dir, ".temp")
          File.write(temp, "new")
          File.touch(temp, File.info(path).modification_time)
          File.rename(temp, path)
          child.output.gets.should eq("ready")
          other = path + ".moved"
          File.rename(path, other)
          child.output.gets.should eq("ready")
          File.delete(other)
          child.output.gets.should eq("ready")
        end
      end
    end

    it "reloads a custom file, rebuilds routes and preserves targets, --using, aliases and argv" do
      Project.open do |project|
        file = File.join(project.dir, "Tasks")
        source = <<-'RUTO'
          # @watch dep.txt
          dep:
              echo dep
          # @alias t
          test:
              echo wrong
          # @watch src/*.cr
          test [sh, file:enabled]: dep
              echo "selected $1"
          # @watch ./flag
          test [sh]: dep
              echo "fallback $1"
          first [sh]:
              echo "first $# ${RUTO_INVOCATION_DIR##*/}"
          RUTO
        File.write(file, source)
        with_watch(project.path, ["-f", "../Tasks", "--using", "sh", "first", "t", "--", "two words"]) do |child|
          read_run = -> { Array.new(3) { child.output.gets } }
          read_run.call.should eq(["first 0 tools", "dep", "fallback two words"])
          File.touch(File.join(project.dir, "enabled"))
          File.touch(File.join(project.dir, "flag"))
          read_run.call.should eq(["first 0 tools", "dep", "selected two words"])
          File.touch(File.join(project.dir, "dep.txt"))
          read_run.call.should eq(["first 0 tools", "dep", "selected two words"])
          File.write(file, "broken header")
          while line = child.error.gets
            break if line.includes?("invalid task header")
          end
          File.write(file, source.sub("selected", "updated").sub("src/*.cr", "other.txt"))
          read_run.call.should eq(["first 0 tools", "dep", "updated two words"])
          File.touch(File.join(project.dir, "other.txt"))
          read_run.call.should eq(["first 0 tools", "dep", "updated two words"])
        end
      end
    end
  {% end %}
end
