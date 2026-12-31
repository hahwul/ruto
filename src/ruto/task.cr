require "levenshtein"

module Ruto
  class Error < Exception
  end

  def self.suggestion(name : String, choices : Enumerable(String)) : String
    return "" unless (2..128).includes?(name.bytesize)
    tolerance = name.bytesize < 5 ? 1 : 2
    match = Levenshtein.find(name, tolerance) do |finder|
      choices.each do |choice|
        finder.test(choice) if (choice.bytesize - name.bytesize).abs <= tolerance
      end
    end
    match ? " Did you mean '#{match}'?" : ""
  end

  # Bulk diagnostics must not scan all names for every broken reference.
  # Bound optional spelling comparisons while still reporting every error.
  def self.dependency_hint(name : String, tasks : Hash(String, Array(Task)), hints : Hash(String, String)) : String
    hints.fetch(name) do
      return "" if hints.size.to_i64 * tasks.size >= 250_000
      hints[name] = suggestion(name, tasks.each_key)
    end
  end

  record Command, text : String, location : String

  # Each declaration is a separate candidate, including repeated names.
  class Task
    getter name : String
    getter condition : String?
    getter dependencies : Array(String)
    getter location : String
    getter doc : String?
    property check : Command?
    getter commands = [] of Command

    def initialize(@name, @condition, @dependencies, @location, @doc = nil)
    end

    def label : String
      condition ? "#{name} [#{condition}]" : name
    end

    def description : String
      "#{label} (#{location})"
    end
  end
end
