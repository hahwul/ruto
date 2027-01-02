module Ruto
  # Argument rules belong to a candidate, so a fallback can have its own
  # interface. Positions are one-based to match the shell's $1, $2, ...
  class ArgumentSpec
    getter minimum = 0
    getter maximum : Int32?
    getter constraints = {} of Int32 => String
    getter choices = {} of Int32 => Set(String)
    @patterns = {} of Int32 => Regex
    @count : String?

    def add_count(text : String, location : String) : Nil
      raise Error.new("#{location}: duplicate @args") if @count
      match = /\A([0-9]+)(?:\.\.([0-9]*))?\z/.match(text)
      if match && (lower = match[1].to_i?)
        upper = match[2]? || match[1]
        limit = upper.to_i?
        if upper.empty? || (limit && limit >= lower)
          @minimum, @maximum, @count = lower, limit, text
          @constraints.each_key { |index| check_position(index, location) }
          return
        end
      end
      raise Error.new("#{location}: invalid argument count. Use '# @args 1', '# @args 1..2' or '# @args 1..'")
    end

    def add_constraint(text : String, location : String) : Nil
      match = /\A([1-9][0-9]*)[ \t]+(.+)\z/.match(text)
      unless match && (index = match[1].to_i?)
        raise Error.new("#{location}: expected '# @arg 1 debug|release' or '# @arg 2 /[0-9]+/'")
      end
      raise Error.new("#{location}: duplicate @arg #{index}") if @constraints.has_key?(index)
      rule = match[2]
      if rule.starts_with?('/')
        unless rule.bytesize > 2 && rule.ends_with?('/') && !rule.matches?(/[[:cntrl:]]/)
          raise Error.new("#{location}: expected a regular expression between slashes")
        end
        # A wrapper group can accidentally balance unmatched parentheses
        # or become part of a trailing extended-mode comment.
        options = Regex::CompileOptions::ANCHORED | Regex::CompileOptions::ENDANCHORED
        @patterns[index] = Regex.new(rule.byte_slice(1, rule.bytesize - 2), options)
      else
        values = rule.split('|')
        unless values.all?(&.matches?(/\A[[:alnum:]_.+-]+\z/))
          raise Error.new("#{location}: invalid choices. Use '# @arg 1 debug|release'")
        end
        @choices[index] = values.to_set
      end
      @constraints[index] = rule
      check_position(index, location)
    rescue ex : ArgumentError
      raise Error.new("#{location}: invalid argument regular expression: #{ex.message}")
    end

    private def check_position(index, location) : Nil
      if (limit = maximum) && index > limit
        raise Error.new("#{location}: @arg #{index} exceeds the maximum of #{limit} arguments")
      end
    end

    def accepts?(index : Int32, value : String) : Bool
      if pattern = @patterns[index]?
        value.valid_encoding? && pattern.matches?(value)
      elsif values = @choices[index]?
        values.includes?(value)
      else
        true
      end
    end

    def usage(name : String, invocation = "ruto", forced : String? = nil) : String
      parts = ["count #{@count || "0.."}"]
      @constraints.each { |index, rule| parts << "$#{index} #{rule}" }
      suffix = maximum == 0 ? "" : " -- ARGS"
      pin = forced ? " --using #{forced}" : ""
      "Usage: #{invocation}#{pin} #{name}#{suffix} (#{parts.join(", ")})"
    end

    def validate(task : Task, arguments : Array(String)?, invocation : String, forced : String? = nil) : Nil
      count = arguments.try(&.size) || 0
      if count < minimum || ((limit = maximum) && count > limit)
        expected = maximum ? @count : "at least #{minimum}"
        noun = minimum == 1 && maximum == 1 ? "argument" : "arguments"
        problem = "expected #{expected} #{noun}, got #{count}"
      elsif arguments
        @constraints.each do |index, rule|
          next unless value = arguments[index - 1]?
          unless accepts?(index, value)
            problem = "argument #{index} must match #{rule}"
            break
          end
        end
      end
      if problem
        raise Error.new("#{task.location}: '#{task.name}' #{problem}\n  #{usage(task.name, invocation, forced)}")
      end
    rescue ex : Regex::Error
      raise Error.new("#{task.location}: argument matching failed: #{ex.message}\n  #{usage(task.name, invocation, forced)}")
    end
  end
end
