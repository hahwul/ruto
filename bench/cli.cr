# Run from the repository root after building a release binary.
# Pass an alternate binary for comparisons or --rss for peak memory.
require "file_utils"

REPORT_RSS  = !!ARGV.delete("--rss")
BINARY      = File.expand_path(ARGV.first? || "bin/ruto")
ENVIRONMENT = {"PATH" => "one:two:three:four:five:six:/bin"}
PREVIEW     = %w[--dry-run start]
SAMPLES     = 9

# Keep the measurement process out of the wall-time samples. The failed
# route benchmark also writes diagnostics, so match only the time report.
def peak_rss(dir, args, expected)
  options, pattern, units = {% if flag?(:darwin) %}
                              {["-l"], /^ *(\d+) +maximum resident set size$/m, 1024.0 * 1024}
                            {% else %}
                              {["-f", "rss=%M"], /^rss=(\d+)$/m, 1024.0}
                            {% end %}
  report = IO::Memory.new
  status = Process.run("/usr/bin/time", options + [BINARY] + args, chdir: dir,
    env: ENVIRONMENT, clear_env: true, error: report)
  match = pattern.match(report.to_s)
  unless status.exit_code? == expected && match
    abort "Could not measure RSS. Check /usr/bin/time (GNU time on Linux)."
  end
  match[1].to_i64 / units
end

abort "--rss requires /usr/bin/time" if REPORT_RSS && !File::Info.executable?("/usr/bin/time")

def measure(label, args = PREVIEW, expected = 0, & : IO ->)
  dir = File.tempname("ruto-bench", nil)
  Dir.mkdir(dir, 0o700)
  begin
    File.open(File.join(dir, "Rutofile"), "w") { |file| yield file }
    times = [] of Float64
    (SAMPLES + 1).times do |index|
      start = Time.instant
      status = Process.run(BINARY, args, chdir: dir, env: ENVIRONMENT, clear_env: true)
      elapsed = Time.instant - start
      unless status.exit_code? == expected
        abort "#{label}: expected exit #{expected}, got #{status}"
      end
      times << elapsed.total_milliseconds unless index.zero?
    end
    result = "#{label.ljust(32)} %8.2f ms" % times.sort![SAMPLES // 2]
    result += "  %7.2f MiB peak RSS" % peak_rss(dir, args, expected) if REPORT_RSS
    puts result
  ensure
    FileUtils.rm_rf(dir)
  end
end

puts "Median of #{SAMPLES} runs after one warm-up (#{BINARY})"
measure("Preview a two-line task") { |io| io.puts "start:\n    echo hi" }

measure("List 15,000 tasks", [] of String) do |io|
  15_000.times { |i| io.puts "t#{i}:\n    echo abc\n    echo 123" }
end

{"List groups across 40,000 tasks" => ["--groups"], "List 40,000 grouped tasks" => ["--list"]}.each do |label, args|
  measure(label, args) do |io|
    40_000.times { |i| io.puts "# @group Area #{i % 24}\n# Run test #{i}.\ntest-#{i}:\n    echo #{i}" }
  end
end

{
  "List"            => ["--list"],
  "Preview"         => PREVIEW,
  "Show"            => %w[--show start],
  "Check format of" => %w[--fmt --check],
}.each do |label, args|
  measure("#{label} a 100,000-line body", args) do |io|
    io.puts "start:\n    ? echo hi"
    100_000.times { io.puts "    echo ABC \"a b\" # test" }
  end
end

{"task" => "start", "alias" => "s"}.each do |label, target|
  measure("Show #{label} beside a large body", ["--show", target]) do |io|
    io.puts "# @alias s\nstart: prep\n    echo ready\nprep:"
    100_000.times { io.puts "    echo ABC \"a b\" # test" }
  end
end

measure("Complete 30,000 tasks", ["--complete-docs"]) do |io|
  30_000.times { |i| io.puts "# Test #{i}\nt#{i}:\n    echo hello\n    echo bye" }
end

measure("Complete 20,000 tool choices", ["--complete", "start", "--using", ""]) do |io|
  20_000.times { |i| io.puts "start [tool#{i}]:\n    :" }
end

measure("Complete 20,000 shared tools", ["--complete", "start", "test", "--using", ""]) do |io|
  20_000.times { |i| io.puts "start [tool#{i}]:\n    :\ntest [tool#{i}]:\n    :" }
end

measure("Check formatting of 30,000 tasks", %w[--fmt --check]) do |io|
  io.puts "base:\n    :"
  30_000.times do |i|
    io.puts "# @group Build\nt#{i} [sh, file:foo]: base  # compile\n    ? test -e t#{i}\n    echo built"
  end
end

measure("Reject a malformed wide header", ["--list"], expected: 2) do |io|
  io.puts "start: bad/dep" + " other" * 100_000
end

measure("Lint 5,000 similar routes", ["--lint"]) do |io|
  5000.times { |i| io.puts "start [sh, tool#{i}]:\n    :" }
end

measure("Show 250 routes sharing a block", %w[--show start]) do |io|
  250.times { io.puts "start [sh]: t0" }
  499.times { |i| io.puts "t#{i}: t#{i + 1}" }
  io.puts "t499 [missing]:\n    :"
end

measure("Diagnose 500 routes to a cycle", %w[--doctor start --json], expected: 2) do |io|
  500.times { io.puts "start: t0" }
  999.times { |i| io.puts "t#{i}: t#{i + 1}" }
  io.puts "t999: t998"
end

measure("5,000 tasks using one tool") do |io|
  io.puts "start: " + 5000.times.map { |i| "t#{i}" }.join(' ')
  5000.times { |i| io.puts "t#{i} [sh]:\n    :" }
end

measure("Diagnose 30,000 independent tasks", ["--doctor"]) do |io|
  30_000.times { |i| io.puts "t#{i} [sh]:\n    :" }
end

measure("Tree with 30,000 prerequisites", %w[--tree start]) do |io|
  io.puts "start: " + 30_000.times.map { |i| "t#{i}" }.join(' ')
  30_000.times { |i| io.puts "t#{i} [sh]:\n    :" }
end

measure("5,000 rejected alternatives") do |io|
  5000.times { io.puts "start [missing]:\n    :" }
  io.puts "start [sh]:\n    :"
end

measure("5,000 other-OS routes", ["start"]) do |io|
  5000.times { |i| io.puts "start [os:windows, tool#{i}]:\n    :" }
  io.puts "start:\n    :"
end

{
  "Preview" => PREVIEW,
  "Lint"    => ["--lint"],
  "Doctor"  => ["--doctor"],
  "Explain" => %w[--why start],
  "Profile" => %w[-q --profile start],
}.each do |label, args|
  measure("#{label} 10,000 steps", args) do |io|
    io.puts "start: t1"
    (1...9999).each { |i| io.puts "t#{i}: t#{i + 1}" }
    io.puts "t9999:\n    :"
  end
end

measure("Missing tool at step 3,000", expected: 2) do |io|
  io.puts "start: t1"
  (1...2999).each { |i| io.puts "t#{i}: t#{i + 1}" }
  io.puts "t2999 [none]:\n    :"
end

measure("Execute 100 shell lines", ["start"]) do |io|
  io.puts "start:"
  100.times { io.puts "    :" }
end
