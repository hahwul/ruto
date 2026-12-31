require "./project_file"

module Ruto
  module Completions
    OPTIONS = %w[--file -f --using --dry-run --list -l --show --doctor --lint --completions --help -h --version -v]
    SHELLS  = %w[bash zsh fish]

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
    def self.suggest(words : Array(String)) : Nil
      prefix = words.pop? || ""
      file = nil
      pending = nil
      tool = nil
      words.each do |word|
        case pending
        when "-f", "--file"
          file = word
        when "--using"
          tool = word
        else
          case word
          when "--", "--help", "-h", "--version", "-v", "--lint", "--doctor", "--list", "-l"
            return
          when "--file", "-f", "--using", "--completions"
            pending = word
            next
          when .starts_with?("--file=")
            file = word.lchop("--file=")
          when .starts_with?("--using=")
            tool = word.lchop("--using=")
          end
        end
        pending = nil
      end

      if pending == "--completions"
        SHELLS.each { |shell| puts shell if shell.starts_with?(prefix) }
      elsif prefix.starts_with?('-') && !pending
        OPTIONS.each { |option| puts option if option.starts_with?(prefix) }
      elsif !pending || pending == "--using"
        ProjectFile.open(file) do |path, label|
          tasks = File.open(path) { |io| Parser.parse(io, label) }
          choices = if pending
                      tasks.compact_map(&.condition)
                    else
                      tasks.compact_map { |task| task.name if !tool || task.condition == tool }
                    end
          choices.uniq.each { |choice| puts choice if choice.starts_with?(prefix) }
        end
      end
    rescue Error
      # Incomplete or absent project files are normal while editing.
    end

    private BASH = <<-'SCRIPT'
      _ruto() {
          local word cur="${COMP_WORDS[COMP_CWORD]}" prev="${COMP_WORDS[COMP_CWORD-1]}"
          COMPREPLY=()
          if [[ $prev == -f || $prev == --file ]]; then
              while IFS= read -r word; do COMPREPLY+=("$word"); done < <(compgen -f -- "$cur")
          else
              while IFS= read -r word; do COMPREPLY+=("$word"); done < <(
                  command ruto --complete "${COMP_WORDS[@]:1:COMP_CWORD-1}" "$cur" 2>/dev/null
              )
          fi
      }
      complete -F _ruto ruto
      SCRIPT

    private ZSH = <<-'SCRIPT'
      #compdef ruto
      _ruto() {
          if [[ $words[CURRENT-1] == -f || $words[CURRENT-1] == --file ]]; then
              _files
              return
          fi
          local suggestions
          suggestions=$(command ruto --complete "${(@)words[2,CURRENT-1]}" "$PREFIX" 2>/dev/null)
          [[ -n $suggestions ]] && compadd -- ${(f)suggestions}
      }
      compdef _ruto ruto
      SCRIPT

    private FISH = <<-'SCRIPT'
      function __ruto_complete
          set -l words (commandline -opc)
          command ruto --complete $words[2..-1] "$(commandline -ct)" 2>/dev/null
      end
      complete -c ruto -f -a '(__ruto_complete)'
      complete -c ruto -s f -l file -r -F
      SCRIPT
  end
end
