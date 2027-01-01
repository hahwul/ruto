module Ruto
  {% if flag?(:darwin) || flag?(:linux) %}
    # Process.new has no process-group option. POSIX spawn establishes the
    # group before /bin/sh can run, fork a pipeline, or exit.
    private lib LibSpawn
      SETPGROUP = 0x02
      SETSIGDEF = 0x04
      SETSIGMASK = 0x08

      {% if flag?(:darwin) %}
        alias Attributes = Void*
      {% else %}
        # Linux spawn.h (glibc and musl). Only libc accesses the fields.
        struct Attributes
          flags : Int32
          group : LibC::PidT
          defaults : LibC::SigsetT
          mask : LibC::SigsetT
          priority : Int32
          policy : Int32
          reserved : Int32[16]
        end
      {% end %}

      fun init = posix_spawnattr_init(Attributes*) : Int32
      fun setflags = posix_spawnattr_setflags(Attributes*, Int16) : Int32
      fun setmask = posix_spawnattr_setsigmask(Attributes*, LibC::SigsetT*) : Int32
      fun setdefault = posix_spawnattr_setsigdefault(Attributes*, LibC::SigsetT*) : Int32
      fun destroy = posix_spawnattr_destroy(Attributes*) : Int32
      fun launch = posix_spawn(LibC::PidT*, UInt8*, Void*, Attributes*, UInt8**, UInt8**) : Int32
    end
  {% end %}

  # Keep process creation and signal routing together. Only a shell we
  # started in its own group can safely receive a group-wide signal.
  class Shell
    {% if flag?(:darwin) || flag?(:linux) %}
      @spawn_env : Pointer(Pointer(UInt8))?
      @own_group = false
    {% end %}

    def initialize(@environment : Hash(String, String))
      {% if flag?(:darwin) || flag?(:linux) %}
        streams = {STDIN, STDOUT, STDERR}
        unless streams.any?(&.closed?)
          # Terminal input and Ctrl-C require the caller's foreground group.
          @own_group = streams.none?(&.tty?)
          @spawn_env = Crystal::System::Env.make_envp(@environment, false)
          # Crystal can reopen a terminal on a private descriptor. The shell
          # inherits the original descriptors, just as it does with Process.new.
          3.times { |fd| IO::FileDescriptor.set_blocking(fd, true) }
        end
      {% end %}
    end

    def start(argv : Array(String)) : Process
      {% if flag?(:darwin) || flag?(:linux) %}
        if envp = @spawn_env
          return spawn_shell(shell_path, argv, envp)
        end
      {% end %}
      Process.new(shell_path, argv, env: @environment,
        input: :inherit, output: :inherit, error: :inherit)
    end

    def signal(child : Process, signal : Signal) : Nil
      {% if flag?(:darwin) || flag?(:linux) %}
        return Process.signal(signal, -child.pid) if @own_group
      {% end %}
      child.signal(signal)
    end

    def finish_cancellation(child : Process, signal : Signal) : Nil
      {% if flag?(:darwin) || flag?(:linux) %}
        # A pipeline stage can be midway through fork when the group is
        # signalled. Reach that last child as the shell exits. The group
        # normally no longer exists, so this final signal is best effort.
        LibC.kill(-child.pid, signal.value) if @own_group
      {% end %}
    end

    private def shell_path : String
      {% if flag?(:win32) %}
        git_shell = File.join(ENV["ProgramFiles"]? || "C:\\Program Files", "Git", "bin", "sh.exe")
        return git_shell if File.file?(git_shell)
        Process.find_executable("sh.exe") || raise Error.new("install Git for Windows or add sh.exe to PATH")
      {% else %}
        "/bin/sh"
      {% end %}
    end

    {% if flag?(:darwin) || flag?(:linux) %}
      private def spawn_shell(path : String, arguments : Array(String), envp : UInt8**) : Process
        argv = [path.to_unsafe]
        arguments.each { |arg| argv << arg.check_no_null_byte.to_unsafe }
        argv << Pointer(UInt8).null

        check LibSpawn.init(out attr)
        begin
          # Clear inherited signal masks and undo Crystal's ignored SIGPIPE.
          LibC.sigemptyset(out defaults)
          check LibSpawn.setmask(pointerof(attr), pointerof(defaults))
          LibC.sigaddset(pointerof(defaults), LibC::SIGPIPE)
          check LibSpawn.setdefault(pointerof(attr), pointerof(defaults))
          flags = LibSpawn::SETSIGDEF | LibSpawn::SETSIGMASK
          # With SETPGROUP, the default group of zero uses the child's PID.
          flags |= LibSpawn::SETPGROUP if @own_group
          check LibSpawn.setflags(pointerof(attr), flags.to_i16)
          check LibSpawn.launch(out pid, path, nil, pointerof(attr), argv, envp)
          Process.new(Crystal::System::Process.new(pid))
        ensure
          LibSpawn.destroy(pointerof(attr))
        end
      end

      private def check(code : Int32) : Nil
        raise IO::Error.from_os_error("posix_spawn", Errno.new(code)) unless code.zero?
      end
    {% end %}
  end
end
