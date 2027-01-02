require "./ruto/cli"

# Batch report fragments even on terminals. Sequential tasks inherit their
# streams, while parallel jobs flush each labelled line as it arrives.
begin
  STDOUT.sync = false
  STDOUT.flush_on_newline = false
  status = Ruto::CLI.run(ARGV)
  # Crystal ignores errors during its final process-wide flush.
  STDOUT.flush unless STDOUT.closed?
  exit status
rescue ex : IO::Error
  begin
    STDERR.puts Ruto::Style.new(STDERR).heading("Error", "I/O error: #{ex.message}")
  rescue IO::Error
    # The caller may have closed both streams.
  end
  exit 2
end
