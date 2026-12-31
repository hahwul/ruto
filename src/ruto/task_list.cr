require "./task"

module Ruto
  # Group membership belongs to the task name, independent of which route
  # can run. Only the JSON listing needs to keep the original candidates.
  class TaskList
    getter descriptions = {} of String => String?
    getter groups = Set(String).new
    getter candidates = {} of String => Array(Task)
    @memberships = {} of String => Set(String)

    def add(task : Task, *, keep_candidate : Bool) : Nil
      @descriptions[task.name] ||= task.doc
      if labels = task.groups
        @groups.concat(labels)
        (@memberships[task.name] ||= Set(String).new).concat(labels)
      end
      (@candidates[task.name] ||= [] of Task) << task if keep_candidate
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
        yield filter, @descriptions.keys.select! { |name| member?(name, filter) }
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
