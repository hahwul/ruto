# Capture only the release number so updates preserve quoting and formatting.
# Package templates get their version from shard.yml at build time.
NUMBER  = /[0-9]+\.[0-9]+\.[0-9]+/
MARKERS = {
  "shard.yml"                          => /^version:[ \t]+(#{NUMBER})[ \t]*\r?$/m,
  "src/ruto/cli.cr"                    => /^  VERSION = "(#{NUMBER})"/m,
  "spec/ruto_spec.cr"                  => /version\.output\.should eq\("ruto (#{NUMBER})\\n"\)/,
  "snap/snapcraft.yaml"                => /^version:[ \t]+'(#{NUMBER})'/m,
  "docs/templates/concepts/bench.html" => /<span class="notation">v(#{NUMBER}) &nbsp;/,
}

record Marker, path : String, source : String, match : Regex::MatchData do
  def version : String
    match[1]
  end

  def update(target : String) : Nil
    return if version == target
    File.write(path, source.sub(match.begin(1)...match.end(1), target))
    puts "  #{path}: #{version} -> #{target}"
  end
end

unless ARGV.empty? || (ARGV.first == "update" && ARGV.size <= 2)
  abort "Usage: crystal run scripts/version.cr [-- update [X.Y.Z]]"
end

# Find every marker before writing any file, including when repairing a mismatch.
markers = MARKERS.map do |path, pattern|
  source = File.read(path)
  matches = source.scan(pattern)
  abort "#{path}: expected one X.Y.Z version, found #{matches.size}" unless matches.size == 1
  Marker.new(path, source, matches.first)
rescue ex : File::Error
  abort ex.message
end

current = markers.first.version
if ARGV.empty?
  width = MARKERS.keys.max_of(&.size)
  markers.each do |marker|
    puts "#{marker.path.ljust(width)}  #{marker.version}"
  end
  unless markers.all? { |marker| marker.version == current }
    abort "Version mismatch. Run bin/ruto vu to synchronize versions."
  end
  puts "Versions match (#{current})."
else
  puts "Current version: #{current}"
  target = ARGV[1]? || begin
    print "New version (blank to keep): "
    STDOUT.flush
    gets.try(&.strip) || ""
  end
  if target.empty?
    puts "No change."
    exit
  end
  abort "Invalid version '#{target}' (expected X.Y.Z)" unless target.matches?(/\A#{NUMBER}\z/)

  markers.each(&.update(target))
  puts "Version: #{target}"
end
