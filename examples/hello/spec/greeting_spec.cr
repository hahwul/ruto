require "spec"
require "../src/greeting"

describe "greeting" do
  it "greets the given name" do
    greeting("Ruto").should eq("Hello, Ruto!")
  end
end
