require "spec"
require "file_utils"
require "../src/ruto/cli"

def with_temp_dir(& : String ->)
  path = File.tempname("ruto-spec", nil)
  Dir.mkdir(path, 0o700)
  begin
    yield path
  ensure
    FileUtils.rm_rf(path)
  end
end
