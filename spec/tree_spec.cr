require "./spec_helper"

describe Ruto::Tree do
  it "starts each traversal with fresh sharing state" do
    resolver = Ruto::Resolver.new(Ruto::Parser.parse("a: x x\nx:\n  :"))
    output = IO::Memory.new
    tree = Ruto::Tree.new(output)
    2.times { tree.selected(["a"], resolver, nil) }
    output.to_s.should eq("a\n├── x\n└── x (shared)\n" * 2)
    output.clear
    tree.all("a", resolver)
    output.to_s.lines.first.should eq("a")
    output.to_s.lines.last.should eq("    └── x (shared)")
  end

  it "resumes siblings after deep paths and bounds branch prefixes" do
    source = String.build do |io|
      1000.times { |i| io.puts "t#{i}: t#{i + 1} leaf" }
      io.puts "t1000: leaf\nleaf:\n  :"
    end
    output = IO::Memory.new
    Ruto::Tree.new(output).selected(["t0"], Ruto::Resolver.new(Ruto::Parser.parse(source)), nil)
    lines = output.to_s.lines
    lines.size.should eq(2002)
    lines[1000].should eq("[depth 1000] " + "│   " * 31 + "├── t1000")
    lines.last.should eq("└── leaf (shared)")
  end
end
