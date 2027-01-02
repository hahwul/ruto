require "./project_file"
require "./resolver"
require "./graph"
require "./jobs"

module Ruto
  module Completions
    OPTIONS = %w[--file -f --jobs -j --using --dry-run --why --tools --without --tree --graph --format --all --web --list -l --groups --group --json --show --doctor --lint --check-shell --init --fmt --check --quiet -q --verbose --profile --watch --completions --help -h --version -v]
    SHELLS  = %w[bash zsh fish]

    # A user can type modifiers before the action, as in --json --dry-run.
    # Keep a suggestion if it fits at least one remaining action.
    private MODIFIERS = {
      nil         => %w[--jobs -j --using --quiet -q --verbose --profile --watch],
      "--dry-run" => %w[--jobs -j --using --tools --without --json],
      "--why"     => %w[--using --tools --without],
      "--tree"    => %w[--using --tools --without --all],
      "--web"     => [] of String,
      "--graph"   => %w[--using --tools --without --all --format],
      "--show"    => %w[--tools --without],
      "--doctor"  => %w[--tools --without --json],
      "--list"    => %w[--json --group],
      "--groups"  => %w[--json],
      "--fmt"     => %w[--check],
      "--init"    => [] of String,
      "--lint"    => %w[--check-shell],
    }
    private NO_TARGET  = %w[--list --groups --lint --init --fmt]
    private ONE_TARGET = %w[--tree --graph --web --show --doctor --why]

    def self.script(shell : String) : String
      case shell
      when "bash" then BASH
      when "zsh"  then ZSH
      when "fish" then FISH
      else
        raise Error.new("unsupported shell '#{shell}'. Choose bash, zsh, or fish")
      end
    end

    # Shell adapters pass completed words and the current prefix as separate
    # arguments. Never send these words through the execution command parser.
    def self.suggest(words : Array(String), docs = false) : Nil
      prefix = words.pop? || ""
      file = nil
      pending = nil
      tool = nil
      jobs = nil
      excluded = Set(String).new
      mode = nil
      targets = Set(String).new
      flags = Set(String).new
      target_count = 0
      last_target = nil
      simulated = nil
      previous = nil
      words.each_with_index do |word, index|
        # Short options can be clustered before a file or job limit.
        if !pending && (cluster = /\A-(q+|l)([fj])/.match(word))
          if cluster[1] == "l"
            return if mode
            mode = "--list"
          else
            flags << "-q"
          end
          word = "-" + cluster[2] + word.byte_slice(cluster[0].bytesize)
        end
        if pending
          option, value = pending, word
          pending = nil
        elsif word.starts_with?("-j") && word != "-j"
          option, value = "-j", word.lchop("-j")
        elsif word.starts_with?("-f") && word != "-f"
          option, value = "-f", word.lchop("-f")
        elsif word.starts_with?('-')
          option, separator, value = word.partition('=')
          return if !separator.empty? && !option.in?("--file", "--jobs", "--using", "--tools", "--without", "--group", "--format")
          option = "--list" if option == "-l"
          case option
          when "--"
            previous = words[index + 1..]
            break
          when "--help", "-h", "--version", "-v"
            return
          when "--file", "-f", "--jobs", "-j", "--completions", "--using", "--tools", "--without", "--group", "--format"
            return if option.in?("--group", "--tools", "--format") && flags.includes?(option)
            if separator.empty?
              pending = option
              next
            end
          when "--list", "--groups", "--lint", "--init", "--fmt", "--show", "--tree", "--graph", "--web", "--doctor", "--dry-run", "--why"
            return if mode && (mode != "--dry-run" || option != mode)
            mode = option
            next
          else
            flags << option
            next
          end
        else
          last_target = word
          targets << word
          target_count += 1
          next
        end

        case option
        when "-j", "--jobs"
          limit = Jobs.limit(value)
          return unless limit && (!jobs || jobs == limit)
          jobs = limit
        when "-f", "--file"
          return if value.empty? || value.starts_with?('-')
          return if file && file != value
          file = value
          next
        when "--using"
          return unless Parser.valid_name?(value)
          return if tool && tool != value
          tool = value
        when "--format"
          return unless Graph::FORMATS.includes?(value)
        when "--group"
          return if value.blank? || value.starts_with?('-')
        when "--tools"
          simulated = value.empty? ? Set(String).new : Parser.tool_list(value)
        when "--without"
          excluded.concat(Parser.tool_list(value))
        when "--completions"
          return
        end
        flags << option
      end

      return if flags.includes?("--tools") && flags.includes?("--without")
      return if flags.includes?("--all") && flags.includes?("--using")
      return if flags.includes?("--verbose") && (flags.includes?("-q") || flags.includes?("--quiet"))
      return unless compatible?(mode, flags, target_count)

      if previous
        return unless last_target && mode.in?(nil, "--dry-run")
        return unless flags.all? { |flag| MODIFIERS[mode].includes?(flag) }
        return suggest_arguments(file, targets, last_target, tool, simulated, excluded, previous, prefix)
      end

      inline = ""
      if !pending && prefix.starts_with?("--")
        option, separator, value = prefix.partition('=')
        if !separator.empty? && option.in?("--using", "--tools", "--without", "--group", "--format")
          return if option.in?("--group", "--tools", "--format") && flags.includes?(option)
          pending = option
          inline = "#{option}="
          prefix = value
        end
      end
      return if pending == "--using" && (tool || prefix.includes?(','))

      if pending == "--completions"
        return if mode || !flags.empty? || !targets.empty?
        SHELLS.each { |shell| puts shell if shell.starts_with?(prefix) }
      elsif pending == "--format"
        return unless option_allowed?(pending, mode, flags, target_count)
        Graph::FORMATS.each { |format| puts inline + format if format.starts_with?(prefix) }
      elsif prefix.starts_with?('-') && !pending
        OPTIONS.each do |option|
          next unless option.starts_with?(prefix) && option_allowed?(option, mode, flags, target_count)
          next if flags.includes?(option) && option != "--without"
          next if jobs && option.in?("-j", "--jobs")
          next if file && option.in?("-f", "--file")
          puts option
        end
      elsif !pending || pending.in?("--using", "--tools", "--without", "--group")
        if pending
          return unless option_allowed?(pending, mode, flags, target_count)
        else
          return unless compatible?(mode, flags, target_count + 1)
        end
        ProjectFile.open(file) do |path, label|
          File.open(path) do |io|
            if pending == "--group"
              Parser.group_names(io, label).each do |name|
                puts inline + name if name.starts_with?(prefix)
              end
            elsif pending
              suggest_tools(io, label, prefix, inline, pending == "--using" ? targets : nil, excluded)
            else
              suggest_tasks(io, label, prefix, tool, docs)
            end
          end
        end
      end
    rescue Error
      # Incomplete or absent project files are normal while editing.
    end

    # After -- consider choices on every receiving task.
    # Route selection does not run checks or require a complete argument list.
    private def self.suggest_arguments(file, targets, last, tool, simulated, excluded, previous, prefix) : Nil
      ProjectFile.open(file) do |path, label|
        tasks = File.open(path) { |io| Parser.parse(io, label, include_commands: false, include_docs: false) }
        resolver = Resolver.new(tasks, simulate: simulated, without: excluded)
        resolver.argument_choices(targets.to_a, last, tool, previous).each do |choice|
          puts choice if choice.starts_with?(prefix)
        end
      end
    end

    private def self.option_allowed?(option, mode, flags, target_count) : Bool
      return true if option.in?("-f", "--file")
      return true if mode.nil? && flags.empty? && target_count.zero?
      return false if option == "--using" && flags.includes?("--all")
      return false if option == "--all" && flags.includes?("--using")
      return false if option == "--without" && flags.includes?("--tools")
      return false if option == "--tools" && flags.includes?("--without")
      if option.in?("-q", "--quiet", "--verbose")
        return false if flags.any?(&.in?("-q", "--quiet", "--verbose"))
      end
      compatible?(mode, flags, target_count, option)
    end

    private def self.compatible?(mode, flags, target_count, option = nil) : Bool
      MODIFIERS.any? do |action, allowed|
        next false if mode && action != mode
        next false if target_count > 0 && NO_TARGET.includes?(action)
        next false if target_count > 1 && ONE_TARGET.includes?(action)
        (!option || allowed.includes?(option) || (!mode && option == action)) && flags.all? { |flag| allowed.includes?(flag) }
      end
    end

    # Buffer matches until the entire file has passed syntax validation.
    private def self.suggest_tasks(io, label, prefix, tool, docs) : Nil
      choices = {} of String => String?
      hidden = Set(String).new
      # A route matching --using may precede the alias declaration.
      aliases = Parser.each_task(io, label, include_commands: false, include_docs: docs, hidden: hidden) do |task|
        next unless tool ? task.tools.includes?(tool) : task.name.starts_with?(prefix)
        choices[task.name] ||= task.doc
      end
      hidden.each { |name| choices.delete(name) }
      aliases.each do |other, name|
        next if hidden.includes?(name)
        next unless other.starts_with?(prefix) && (!tool || choices.has_key?(name))
        choices[other] = docs ? "Alias for #{name}" : nil
      end
      choices.each do |name, doc|
        next unless name.starts_with?(prefix)
        STDOUT << name
        if docs && doc
          STDOUT << '\t' << description(doc)
        end
        STDOUT << '\n'
      end
    end

    # A tab separates the name and its description for shells and editors.
    # Most comments have no control characters and can be used as-is.
    private def self.description(text : String) : String
      text.each_char do |char|
        return text.gsub(/[[:cntrl:]]/, ' ') if char.control?
      end
      text
    end

    private def self.suggest_tools(io, label, prefix, inline, targets : Set(String)?, excluded : Set(String)) : Nil
      # Index earlier names once and preserve the typed list verbatim.
      if targets
        partial = prefix
      else
        previous, separator, suffix = prefix.rpartition(',')
        excluded.concat(Parser.tool_list(previous)) unless separator.empty?
        partial = suffix.lstrip
        inline += prefix.byte_slice(0, prefix.bytesize - partial.bytesize)
      end
      # --using pins all named targets, while simulations also affect
      # prerequisites and must offer tools from the entire project.
      # Read again only for an aliased target, which may be declared after
      # its first route. Ignore unrelated tasks when ordering suggestions.
      choices, aliases = tool_choices(io, label, targets, partial, excluded)
      if targets && targets.any? { |name| aliases.has_key?(name) }
        canonical = targets.map { |name| aliases[name]? || name }.to_set
        io.rewind
        choices, _ = tool_choices(io, label, canonical, partial, excluded)
      end
      choices.each { |name| STDOUT << inline << name << '\n' }
    end

    private def self.tool_choices(io, label, targets, partial, excluded)
      choices = Set(String).new
      target_count = targets.try(&.size) || 0
      # Index tools per target. A large menu shared by two targets needs
      # two sets, while choices preserves the first occurrence of each tool.
      matches = {} of String => Set(String) if target_count > 1
      aliases = Parser.each_task(io, label, include_commands: false, include_docs: false) do |task|
        next if task.conditions.empty?
        next if targets && !targets.empty? && !targets.includes?(task.name)
        tools = matches.try &.put_if_absent(task.name) { Set(String).new }
        task.each_tool do |choice|
          next unless choice.starts_with?(partial) && !excluded.includes?(choice)
          choices << choice
          tools.try &.add(choice)
        end
      end
      if matches
        choices.reject! { |name| matches.size != target_count || !matches.each_value.all?(&.includes?(name)) }
      end
      {choices, aliases}
    end

    private BASH = <<-'SCRIPT'
      _ruto() {
          local word doc hints="" cur="${COMP_WORDS[COMP_CWORD]}" prev="" after_separator=""
          local -a words=()
          # Readline normally splits --using=docker into three words.
          for word in "${COMP_WORDS[@]:1:COMP_CWORD-1}"; do
              if [[ -z $after_separator ]]; then
                  case "$prev:$word" in
                      --using:=|--tools:=|--without:=|--file:=|--jobs:=|--group:=|--format:=) continue ;;
                  esac
                  [[ $word == -- ]] && after_separator=yes
              fi
              words+=("$word")
              prev=$word
          done
          COMPREPLY=()
          if [[ -z $after_separator && ( $prev == -f || $prev == --file ) ]]; then
              while IFS= read -r word; do COMPREPLY+=("$word"); done < <(compgen -f -- "$cur")
          else
              while IFS=$'\t' read -r word doc; do
                  if [[ -z $after_separator && ( $prev == --group || $cur == --group=* ) ]]; then
                      printf -v word '%q' "$word"
                  fi
                  COMPREPLY+=("$word")
                  [[ -n $doc ]] && hints+=$'\n'"$word  $doc"
              done < <(
                  command ruto --complete-docs "${words[@]}" "$cur" 2>/dev/null
              )
              if [[ -t 2 && -n $hints && ${#COMPREPLY[@]} -gt 1 && ${COMP_TYPE:-63} == 63 ]]; then
                  printf '%s\n' "$hints" >&2
              fi
          fi
      }
      complete -F _ruto ruto
      SCRIPT

    private ZSH = <<-'SCRIPT'
      #compdef ruto
      _ruto() {
          if (( ! ${words[2,CURRENT-1][(Ie)--]} )) && [[ $words[CURRENT-1] == -f || $words[CURRENT-1] == --file ]]; then
              _files
              return
          fi
          local word doc annotated=""
          local -a matches display
          while IFS=$'\t' read -r word doc; do
              matches+=("$word")
              display+=("$word${doc:+  $doc}")
              [[ -n $doc ]] && annotated=yes
          done < <(command ruto --complete-docs "${(@)words[2,CURRENT-1]}" "$PREFIX" 2>/dev/null)
          (( ${#matches} )) || return 1
          if [[ -n $annotated ]]; then
              compadd -d display -- "${matches[@]}"
          else
              compadd -- "${matches[@]}"
          fi
      }
      if [[ $ZSH_EVAL_CONTEXT == *:file ]]; then
          compdef _ruto ruto
      else
          _ruto "$@"
      fi
      SCRIPT

    private FISH = <<-'SCRIPT'
      function __ruto_complete
          set -l words (commandline -opc)
          command ruto --complete-docs $words[2..-1] "$(commandline -ct)" 2>/dev/null
      end
      complete -c ruto -f -a '(__ruto_complete)'
      complete -c ruto -s f -l file -r -F
      SCRIPT
  end
end
