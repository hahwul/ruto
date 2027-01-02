require "./cli_helper"

describe "Indented shebangs" do
  it "rejects a script header before formatting, planning or starting a shell" do
    source = "first:\n    log first\ndemo:\n    #!/usr/bin/env bash\n    export MODE=release\n    echo \"$MODE\"\n"
    Project.open(source) do |project|
      project.tool("log")
      [%w[--lint], %w[--fmt --check], %w[--fmt], %w[--show demo], %w[--dry-run demo], %w[first demo]].each do |args|
        result = project.run(args)
        result.code.should eq(2)
        result.output.should be_empty
        result.error.should contain("Rutofile:4: unsupported indented shebang in 'demo'")
        result.error.should contain("Move the body to a script")
      end
      File.read(File.join(project.dir, "Rutofile")).should eq(source)
      project.calls.should be_empty
    end
  end

  it "recognizes a leading shebang after comments, blank lines or a check" do
    ["\n\t# note\n", "\t? test -e done\n"].each do |prefix|
      expect_raises(Ruto::Error, "shebang") do
        Ruto::Parser.parse("run:\n#{prefix}\t#!/bin/sh\n\t:\n")
      end
    end
  end

  it "leaves ordinary comments, top-level shebangs and literal shell text alone" do
    source = "#!/usr/bin/env ruto\nrun:\n  # ! note\n  echo '#!/bin/sh'\n  #! later comment\n"
    Ruto::Parser.parse(source).first.commands.map(&.text).should eq(["echo '#!/bin/sh'"])
  end
end
