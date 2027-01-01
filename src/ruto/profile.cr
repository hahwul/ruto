require "./style"

module Ruto
  class Profile
    private record Sample, name : String, milliseconds : Float64, outcome : Symbol
    private BAR_WIDTH = 18

    @samples = [] of Sample

    def record(name : String, elapsed : Time::Span, outcome : Symbol) : Nil
      @samples << Sample.new(name, elapsed.total_milliseconds, outcome)
    end

    def report(io : IO, style : Style, total : Time::Span) : Nil
      longest = 0.0
      width = 5
      @samples.each do |sample|
        longest = Math.max(longest, sample.milliseconds)
        size = sample.name.size
        width = size if width < size <= 32
      end
      # Keep progress synchronous. Only batch the final report, which can
      # contain thousands of rows even if just one task runs a command.
      rows = IO::Memory.new
      padding = (" " * (width + 2)).to_slice
      rows.puts style.heading("Profile")
      @samples.each do |sample|
        bar = bar_for(sample.milliseconds, longest)
        rows << "  " << sample.name
        rows.write(padding[Math.min(width, sample.name.size)..])
        rows << duration(sample.milliseconds)
        rows << "  " << style.accent(bar) unless bar.empty?
        case sample.outcome
        when :skipped then rows << "  " << style.warning("skipped")
        when :failed  then rows << "  " << style.error("failed")
        end
        rows << '\n'
        if rows.size >= 16 * 1024
          io.write(rows.to_slice)
          rows.clear
        end
      end
      rows.puts "  #{"Total".ljust(width)}  #{duration(total.total_milliseconds)}"
      io.write(rows.to_slice)
    end

    private def duration(ms : Float64) : String
      # Dependency-only tasks commonly finish below the display precision.
      return "   0.00 ms" if 0 <= ms < 0.005
      Style.duration(ms).rjust(10)
    end

    private def bar_for(ms : Float64, longest : Float64) : String
      return "" if ms.zero?
      cells = (ms / longest * BAR_WIDTH).round.to_i
      cells.zero? ? "▏" : "█" * cells
    end
  end
end
