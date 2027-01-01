require "./cli_helper"

{% if flag?(:linux) || flag?(:darwin) %}
  @[Link("util")]
  private lib LibPTY
    fun openpty(master : Int32*, slave : Int32*, name : UInt8*, termios : Void*, size : Void*) : Int32
  end

  describe "terminal execution" do
    it "keeps the shell in Ruto's process group for input and forwards direct signals" do
      Project.open(<<-'RUTO') do |project|
        run:
            trap 'echo stopped; exit 0' TERM; echo $$; read -r line; echo "got $line"; read -r next
            echo unexpected
        RUTO
        if LibPTY.openpty(out master, out slave, nil, nil, nil) != 0
          raise IO::Error.from_errno("openpty")
        end
        input = IO::FileDescriptor.new(slave)
        terminal = IO::FileDescriptor.new(master)
        begin
          terminal.close_on_exec = true
          child = Process.new(Project::BINARY, ["run"], chdir: project.dir, input: input, output: :pipe)
          child.output.read_timeout = 5.seconds
          pid = child.output.gets.not_nil!.to_i
          Process.pgid(pid).should eq(Process.pgid(child.pid))
          terminal.puts "hello"
          terminal.flush
          child.output.gets.should eq("got hello")
          child.signal(Signal::TERM)
          child.output.gets_to_end.should eq("stopped\n")
        ensure
          terminal.close
          input.close
          status = child.try(&.wait)
        end
        status.not_nil!.exit_code.should eq(143)
      end
    end
  end
{% end %}
