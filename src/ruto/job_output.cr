require "wait_group"

module Ruto
  # Drain both pipes while the shell runs. Bound buffering even for a command
  # that never writes a newline, and keep each labelled write together.
  class JobOutput
    @lock = Mutex.new

    def initialize(@log : IO)
    end

    def capture(name : String, &)
      readers = WaitGroup.new
      failure = nil
      IO.pipe(write_blocking: true) do |stdout, out_writer|
        IO.pipe(write_blocking: true) do |stderr, err_writer|
          { {stdout, STDOUT}, {stderr, @log} }.each do |input, destination|
            readers.spawn do
              while line = input.gets(64 * 1024)
                write(destination, "[#{name}] #{line}")
              end
            rescue ex
              failure ||= ex
              input.close
            end
          end
          begin
            result = yield out_writer, err_writer
          ensure
            out_writer.close
            err_writer.close
            readers.wait
          end
          if ex = failure
            raise ex
          end
          result
        end
      end
    end

    def write(destination : IO, line : String) : Nil
      @lock.synchronize do
        destination.puts line
        destination.flush
      end
    end
  end
end
