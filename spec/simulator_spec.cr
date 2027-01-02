require "./cli_helper"
require "http/client"

private def with_simulator(project : Project, *args, &)
  child = Process.new(Project::BINARY, ["--web", *args], chdir: project.dir, output: :pipe,
    error: :inherit, clear_env: true, env: {"PATH" => project.path})
  begin
    child.output.read_timeout = 5.seconds
    url = child.output.gets.not_nil!.split.last
    url.should match(%r{^http://127\.0\.0\.1:\d+/[0-9a-f]+/$})
    yield url
  ensure
    child.terminate
    child.wait
  end
end

private def preview(url, query = "")
  response = HTTP::Client.get(url + "plan" + query)
  response.status_code.should eq(200)
  JSON.parse(response.body)
end

describe "ruto --web" do
  it "follows the hello routes through fallback, failure and recovery without installed tools" do
    Project.open(Project::EXAMPLE) do |project|
      with_simulator(project, "build") do |url|
        initial = preview(url)
        initial["target"].should eq("build")
        initial["tools"].as_a.map(&.as_s).should eq(%w[crystal shards docker])
        initial["detected"].as_a.should be_empty
        initial["command"].should eq("ruto --tools '' --tree --all build")
        local = ["deps [shards]", "build [crystal]"]
        {
          %w[crystal shards docker] => local,
          %w[crystal docker]        => ["build [docker]"],
          %w[crystal]               => [] of String,
          %w[crystal shards]        => local,
        }.each do |tools, steps|
          data = preview(url, "?target=build&tool=" + tools.join("&tool="))
          data["steps"].as_a.map(&.as_s).should eq(steps)
          graph = data["graph"]
          tree = project.run("--tree", "--all", "--tools", tools.join(','), "build")
          diagram = project.run("--graph", "--all", "--tools", tools.join(','), "build")
          graph.as_h.each_value do |routes|
            routes.as_a.each do |route|
              line = tree.output.lines.find!(&.ends_with?("(#{route["location"]})"))
              line.includes?("(selected)").should eq(route["status"] == "selected")
              node = diagram.output.lines.find!(&.starts_with?("  #{route["id"]}["))
              node.should end_with(":::#{route["status"]}")
              route["blockers"].as_a.each { |reason| line.should contain(reason.as_s) }
            end
          end
          graph["deps"][0]["check"].should eq("unknown")
          unless tools.includes?("shards")
            graph["build"][0]["blockers"][0].should eq("blocked dependency 'deps'")
            graph["deps"][0]["blockers"][0].should eq("'shards' missing from simulated tools")
          end
        end
        preview(url, "?target=release&tool=crystal&tool=shards")["steps"].as_a.map(&.as_s).should eq(
          ["deps [shards]", "build [crystal]", "test [crystal]", "release"])
      end
    end
  end

  it "retains PATH detection and real project conditions without returning or running commands" do
    Project.open do |project|
      project.tool("cc")
      dir = File.join(project.dir, "sub dir")
      Dir.mkdir(dir)
      file = "sub dir/Tasks"
      source = <<-RUTO
        # @alias b
        build [cc, os:#{Ruto::Resolver::HOST_OS}, file:marker]:
            ? cc secret-check
            cc secret-command
        build [cc]:
            cc fallback
        broken: missing
        loop: loop
        RUTO
      path = File.join(project.dir, file)
      File.write(path, source)
      with_simulator(project, "b", "-f", file) do |url|
        data = preview(url)
        data["target"].should eq("build")
        data["detected"][0].should eq("cc")
        data["command"].should eq("ruto -f 'sub dir/Tasks' --tools cc --tree --all build")
        data["graph"]["build"][0]["blockers"][0].should eq("missing file 'marker'")
        data["graph"]["build"][1]["status"].should eq("selected")
        data.to_json.should_not contain("secret")
        File.touch(File.join(dir, "marker"))
        route = preview(url)["graph"]["build"][0]
        route["status"].should eq("selected")
        route["os"].should eq(Ruto::Resolver::HOST_OS)
        route["files"][0].should eq("marker")
        route["check"].should eq("unknown")
        preview(url, "?target=broken")["error"].as_s.should contain("undefined task 'missing'")
        preview(url, "?target=loop")["error"].as_s.should contain("potential circular dependency")
        preview(url, "?target=build")["steps"].as_a.should be_empty
        preview(url)["graph"]["build"][0]["status"].should eq("selected")
      end
      File.read(path).should eq(source)
      File.exists?(File.join(dir, "calls")).should be_false
    end
  end

  it "serves only the local preview and accepts declared targets and tools" do
    Project.open("run:\n    echo private") do |project|
      with_simulator(project) do |url|
        page = HTTP::Client.get(url)
        page.body.should contain("Route simulator")
        page.headers["Cache-Control"].should eq("no-store")
        HTTP::Client.get(url + "app.js").status_code.should eq(200)
        HTTP::Client.get(url + "style.css").status_code.should eq(200)
        HTTP::Client.get(url + "Rutofile").status_code.should eq(404)
        HTTP::Client.get(url + "plan?target=missing").status_code.should eq(400)
        HTTP::Client.get(url + "plan?target=run&tool=missing").status_code.should eq(400)
        HTTP::Client.post(url + "plan").status_code.should eq(403)
        HTTP::Client.get(url, headers: HTTP::Headers{"Host" => "example.org"}).status_code.should eq(403)
        preview(url)["steps"][0].should eq("run")
      end
    end
  end

  it "can select every tool even when the encoded query exceeds 8 KiB" do
    tools = Array.new(700) { |i| "c++#{i}" }
    Project.open("build [#{tools.join(',')}]:\n    echo ok") do |project|
      with_simulator(project) do |url|
        query = tools.join { |tool| "&tool=#{URI.encode_www_form(tool)}" }
        preview(url, "?target=build" + query)["graph"]["build"][0]["status"].should eq("selected")
      end
    end
  end

  it "rejects unknown targets and execution options before starting a server" do
    Project.open("run:\n    log") do |project|
      project.tool("log")
      [%w[missing], %w[run run], %w[run -- arg], %w[--dry-run run], %w[--using log run],
       %w[--json], %w[--tools log], %w[--without log], %w[--profile], %w[--watch run], %w[--jobs 2 run], %w[--tree run], %w[--graph run], %w[--format dot]].each do |args|
        project.run(["--web"] + args).code.should eq(2)
      end
      project.calls.should be_empty
    end
  end
end
