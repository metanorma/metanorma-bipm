require "yaml"
require "tempfile"
require "rubocop"

# Guards the RSpec cops that were fixed in spec/ against being grandfathered
# again in .rubocop_todo.yml.
RSpec.describe RuboCop::ConfigLoader do
  let(:root) { File.expand_path("../..", __dir__) }
  let(:todo) do
    YAML.safe_load_file(File.join(root, ".rubocop_todo.yml")) || {}
  end
  # RuboCop's report goes to a Tempfile so it never lands in the repo, where
  # the lane's `git add -A` would commit it and the gemspec would ship it.
  let(:report) { Tempfile.new(["rubocop", ".txt"]) }

  fixed = %w[
    AnyInstance BeforeAfterAll DescribeClass DescribedClass InstanceVariable
    LeakyLocalVariable MultipleExpectations MultipleMemoizedHelpers
    ReceiveMessages VerifiedDoubles
  ]

  fixed.each do |cop|
    it "does not grandfather RSpec/#{cop} in .rubocop_todo.yml" do
      expect(todo).not_to have_key("RSpec/#{cop}")
    end
  end

  after { report.close! }

  it "names only files that exist in .rubocop_todo.yml" do
    paths = todo.values.flat_map { |cfg| Array(cfg["Exclude"]) }
    missing = paths.grep_v(/\*/).reject { |p| File.exist?(File.join(root, p)) }
    expect(missing).to be_empty
  end

  it "writes its RuboCop report outside the repo" do
    expect(File.expand_path(report.path)).not_to start_with("#{root}/")
  end

  it "finds no SpecFilePathFormat or LineLength offense outside the todo " \
     "exclusions in spec/" do
    status = Dir.chdir(root) do
      RuboCop::CLI.new.run(
        ["--cache", "false", "--format", "emacs", "--out", report.path,
         "--only", "RSpec/SpecFilePathFormat,Layout/LineLength", "spec"],
      )
    end
    expect(status).to eq(0), File.read(report.path)
  end
end
