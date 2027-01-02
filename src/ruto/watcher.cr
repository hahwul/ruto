require "./executor"

module Ruto
  # One cycle covers planning, execution and the wait for the next edit.
  # The caller stays in the directory selected by ProjectFile.open.
  class Watcher
    private POLL  = 100.milliseconds
    private QUIET = 150.milliseconds

    @includes = [] of String
    @excludes = [] of String
    @changed_at : Time::Instant?
    @previous : Hash(String, File::Info)

    def initialize(@file : String, initial : File::Info?, plan : ExecutionPlan? = nil)
      plan.try &.steps.each do |step|
        step.task.watch_patterns.try &.each do |pattern|
          if pattern.starts_with?('!')
            @excludes << pattern.lchop('!').lchop("./")
          else
            glob = pattern.lchop("./")
            glob += "/*" if glob == "**" || glob.ends_with?("/**")
            @includes << glob
          end
        end
      end
      @includes << "**/*" if @includes.empty?
      @includes.uniq!
      @excludes.uniq!
      @previous = snapshot(initial)
    end

    def run(plan : ExecutionPlan, executor : Executor) : Nil
      # Keep observing even if a command blocks for a long time. Once an
      # edit is pending, further changes can only delay the same rerun.
      done = Channel(Exception?).new(1)
      spawn do
        begin
          executor.run(plan)
          done.send(nil)
        rescue ex
          done.send(ex)
        end
      end
      loop do
        select
        when error = done.receive
          raise error if error
          return
        when timeout(POLL)
          poll unless @changed_at
        end
      end
    end

    def wait(executor : Executor) : Nil
      until executor.cancelled
        poll
        if changed = @changed_at
          return if Time.instant - changed >= QUIET
        end
        sleep POLL
      end
    end

    private def poll : Nil
      current = snapshot(File.info?(@file))
      if @previous.size != current.size || current.any? { |path, info| changed?(@previous[path]?, info) }
        @changed_at = Time.instant
      end
      @previous = current
    end

    private def changed?(old : File::Info?, info : File::Info) : Bool
      !old || old.size != info.size || old.modification_time != info.modification_time || !old.same_file?(info)
    end

    private def snapshot(config : File::Info?) : Hash(String, File::Info)
      files = {} of String => File::Info
      files[@file] = config if config
      @includes.each do |glob|
        begin
          Dir.glob(glob) do |path|
            next if path == @file || @excludes.any? { |pattern| File.match?(pattern, Path[path]) }
            if (info = File.info?(path)) && info.file?
              files[path] = info
            end
          end
        rescue File::Error
          # A directory can disappear or be replaced while globbing.
        end
      end
      files
    end
  end
end
