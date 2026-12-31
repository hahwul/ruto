# Run from the repository root after building a release binary.
# An optional first argument selects a different binary for comparisons.
require "file_utils"

BINARY      = File.expand_path(ARGV.first? || "bin/ruto")
ENVIRONMENT = {"PATH" => "one:two:three:four:five:six:/bin"}
PREVIEW     = %w[--dry-run start]
SAMPLES     = 9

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
    puts "#{label.ljust(32)} %8.2f ms" % times.sort![SAMPLES // 2]
  ensure
    FileUtils.rm_rf(dir)
  end
end

puts "Median of #{SAMPLES} runs after one warm-up (#{BINARY})"
measure("Preview a two-line task") { |io| io.puts "start:\n    echo hi" }

measure("List 15,000 tasks", [] of String) do |io|
  15_000.times { |i| io.puts "t#{i}:\n    echo abc\n    echo 123" }
end

measure("5,000 tasks using one tool") do |io|
  io.puts "start: " + 5000.times.map { |i| "t#{i}" }.join(' ')
  5000.times { |i| io.puts "t#{i} [sh]:\n    :" }
end

measure("5,000 rejected alternatives") do |io|
  5000.times { io.puts "start [missing]:\n    :" }
  io.puts "start [sh]:\n    :"
end

{"Preview" => PREVIEW, "Lint" => ["--lint"], "Doctor" => ["--doctor"]}.each do |label, args|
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
