require "./spec_helper"

describe Ruto::Linter do
  it "checks single dependencies, duplicates and alternatives in the same project" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      all: build
      build: setup setup
      setup:
        :
      setup [cc]:
        :
      test: missing
      RUTO
    issues = Ruto::Linter.new(tasks).issues
    issues.size.should eq(3)
    issues[0].should contain("Rutofile:2: duplicate dependency 'setup'")
    issues[1].should contain("Rutofile:5: unreachable candidate")
    issues[2].should contain("Rutofile:7: undefined task 'missing'")
  end

  it "points to the earliest matching declaration regardless of requirement order" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      build [cc]: setup
      build [ld]: setup
      build:
        :
      build [ld, cc]: setup
      setup:
        :
      RUTO
    issues = Ruto::Linter.new(tasks).issues
    issues.size.should eq(1)
    issues.first.should contain("build [cc] (Rutofile:1)")
  end

  it "distinguishes same-named tools and dependencies when checking subsets" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      all [local, a]: b
      all [local, b]: a
      all: a b
      all [b, local]: b a
      a:
        :
      b:
        :
      RUTO
    issues = Ruto::Linter.new(tasks).issues
    issues.size.should eq(1)
    issues.first.should contain("all [local, b] (Rutofile:2)")
  end

  it "matches long condition sets against smaller and reordered requirements" do
    tasks = Ruto::Parser.parse("go [c, a]: prep\ngo [b, d, c, e, a]: prep other\nprep:\n  :\nother:\n  :")
    issues = Ruto::Linter.new(tasks).issues
    issues.size.should eq(1)
    issues.first.should contain("go [c, a] (Rutofile:1)")
  end

  it "checks dependencies of every alternative, including unreachable ones" do
    tasks = Ruto::Parser.parse(<<-RUTO, "tasks.ruto")
      build:
        echo ok
      build [missing]: bundl bundl
      bundle:
        echo bundle
      RUTO
    issues = Ruto::Linter.new(tasks).issues
    issues.size.should eq(3)
    issues[0].should contain("tasks.ruto:3: undefined task 'bundl'")
    issues[0].should contain("Did you mean 'bundle'?")
    issues[1].should contain("duplicate dependency 'bundl'")
    issues[2].should contain("unreachable candidate 'build [missing]'")
    issues[2].should contain("tasks.ruto:1")
  end

  it "distinguishes shadowed candidates from viable alternatives for the same tool" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      deps [shards]:
        shards install
      build [crystal]: deps
      build [docker]: deps
      build [crystal]:
        crystal build src/app.cr
      build [crystal]: deps extra
      extra:
        echo extra
      RUTO
    issues = Ruto::Linter.new(tasks).issues
    issues.size.should eq(1)
    issues.first.should contain("Rutofile:7: unreachable candidate")
    issues.first.should contain("Rutofile:3")
  end

  it "finds potential cycles across declarations regardless of PATH" do
    tasks = Ruto::Parser.parse(<<-RUTO)
      build [cc]:
        cc main.c
      build [alternate]: deps
      deps [missing]: build
      other: other
      RUTO
    issues = Ruto::Linter.new(tasks).issues
    issues.size.should eq(2)
    issues.first.should contain("Rutofile:4: potential circular dependency: build -> deps -> build")
    issues.last.should contain("other -> other")
  end

  it "keeps postorder and cycle positions local to each disconnected component" do
    tasks = Ruto::Parser.parse("top: leaf\nleaf:\n  :\nother: leaf loop\nloop: loop\nlast: leaf")
    groups = Ruto::Task.by_name(tasks)
    cycles = [] of String
    order = Ruto.dependency_order(groups, groups.each_key) { |_, path| cycles << path }
    cycles.should eq(["loop -> loop"])
    order.should eq(%w[leaf top loop other last])
  end

  it "walks long chains and shared dependencies iteratively" do
    input = String.build do |io|
      10_000.times { |i| io.puts "task#{i}: task#{i + 1} shared" }
      io.puts "task10000: shared\nshared:\n  :"
    end
    Ruto::Linter.new(Ruto::Parser.parse(input)).issues.should be_empty
  end

  it "reports each cycle without duplicating the entire chain leading into it" do
    input = String.build do |io|
      2_000.times { |i| io.puts "t#{i}: t#{i + 1} t#{i}" }
      io.puts "t2000: nested\nnested: t2000"
    end
    issues = Ruto::Linter.new(Ruto::Parser.parse(input)).issues
    issues.size.should eq(2_001)
    issues.first.should eq("Rutofile:2002: potential circular dependency: t2000 -> nested -> t2000")
    issues[1].should eq("Rutofile:2000: potential circular dependency: t1999 -> t1999")
    issues.last.should eq("Rutofile:1: potential circular dependency: t0 -> t0")
  end

  it "keeps reporting every broken reference in a large batch of typos" do
    source = String.build do |io|
      1000.times { |i| io.puts "task#{i}: mask#{i}" }
      io.puts "last: mask0"
    end
    issues = Ruto::Linter.new(Ruto::Parser.parse(source)).issues
    issues.size.should eq(1001)
    issues.first.should contain("Did you mean 'task0'?")
    issues[-2].should contain("undefined task 'mask999'")
    issues.last.should contain("Did you mean 'task0'?")
  end
end
