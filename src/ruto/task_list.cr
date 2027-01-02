require "./task"

module Ruto
  # Group membership belongs to the task name, independent of which route
  # can run. Only the JSON listing needs to keep the original candidates.
  class TaskList
    getter descriptions = {} of String => String?
    getter groups = Set(String).new
    getter candidates = {} of String => Array(Task)
    @aliases = {} of String => Array(String)
    # Most grouped tasks have one label. Allocate a set only when a distinct
    # second label appears, possibly on a later candidate.
    @memberships = {} of String => (Tuple(String) | Set(String))

    def add(task : Task, *, keep_candidate : Bool) : Nil
      @descriptions[task.name] ||= task.doc
      add_groups(task)
      @candidates.put_if_absent(task.name) { Array(Task).new(1) } << task if keep_candidate
    end

    def add_groups(task : Task) : Nil
      task.groups.try &.each { |label| add_group(task.name, label) }
    end

    getter? has_private = false

    def hide(names : Set(String)) : Nil
      @has_private = true
      names.each do |name|
        @descriptions.delete(name)
        @memberships.delete(name)
        @candidates.delete(name)
      end
      visible_groups = Set(String).new
      @memberships.each_value { |labels| visible_groups.concat(labels) }
      @groups.select! { |label| visible_groups.includes?(label) }
    end

    def add_alias(name : String, other : String) : Nil
      (@aliases[name] ||= [] of String) << other
    end

    def each_alias(name : String, & : String ->) : Nil
      @aliases[name]?.try &.each { |other| yield other }
    end

    def aliases_for(name : String) : Array(String)
      @aliases[name]? || [] of String
    end

    def labels(names : Array(String)) : Array(String)
      @aliases.empty? ? names : names.map { |name| label(name) }
    end

    def label(name : String) : String
      names = @aliases[name]?
      names ? "#{name} (#{names.join(", ")})" : name
    end

    private def add_group(name : String, label : String) : Nil
      @groups << label
      case labels = @memberships[name]?
      when Nil
        @memberships[name] = {label}
      when Tuple
        @memberships[name] = Set{labels.first, label} unless labels.first == label
      else
        labels << label
      end
    end

    def each_group(name : String, & : String ->) : Nil
      @memberships[name]?.try &.each { |label| yield label }
    end

    def groups_for(name : String) : Array(String)
      @memberships[name]?.try(&.to_a) || [] of String
    end

    def member?(name : String, group : String) : Bool
      !!@memberships[name]?.try(&.includes?(group))
    end

    # A later candidate can add an earlier task to a group. Build sections
    # only after parsing, in first-task order and first-group order.
    def each_section(filter : String?, & : String?, Array(String) ->) : Nil
      if filter
        yield filter, @descriptions.each_key.select { |name| member?(name, filter) }.to_a
      elsif @groups.empty?
        yield nil, @descriptions.keys
      else
        ungrouped = [] of String
        sections = @groups.to_h { |group| {group, [] of String} }
        @descriptions.each_key do |name|
          if labels = @memberships[name]?
            labels.each { |label| sections[label] << name }
          else
            ungrouped << name
          end
        end
        yield nil, ungrouped unless ungrouped.empty?
        sections.each { |group, names| yield group, names }
      end
    end
  end
end
