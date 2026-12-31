require "./ruto/cli"

# Batch redirected reports. Interactive terminals are synchronous and task
# output goes straight to the inherited file descriptor.
begin
  STDOUT.flush_on_newline = false
  status = Ruto::CLI.run(ARGV)
  # Crystal ignores errors during its final process-wide flush.
  STDOUT.flush unless STDOUT.closed?
  exit status
rescue ex : IO::Error
  begin
    STDERR.puts "ruto: I/O error: #{ex.message}"
  rescue IO::Error
    # The caller may have closed both streams.
  end
  exit 2
end
