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
      longest = @samples.max_of?(&.milliseconds) || 0.0
      width = 5
      @samples.each do |sample|
        size = sample.name.size
        width = size if width < size <= 32
      end
      io.puts "ruto: #{style.accent("profile")}"
      @samples.each do |sample|
        bar = bar_for(sample.milliseconds, longest)
        io << "  " << sample.name.ljust(width) << "  " << duration(sample.milliseconds)
        io << "  " << style.accent(bar) unless bar.empty?
        case sample.outcome
        when :skipped then io << "  " << style.warning("skipped")
        when :failed  then io << "  " << style.error("failed")
        end
        io << '\n'
      end
      io.puts "  #{"Total".ljust(width)}  #{duration(total.total_milliseconds)}"
    end

    private def duration(ms : Float64) : String
      (ms >= 1000 ? "%.2f s" % (ms / 1000) : "%.2f ms" % ms).rjust(10)
    end

    private def bar_for(ms : Float64, longest : Float64) : String
      return "" if ms.zero?
      cells = (ms / longest * BAR_WIDTH).round.to_i
      cells.zero? ? "▏" : "█" * cells
    end
  end
end
