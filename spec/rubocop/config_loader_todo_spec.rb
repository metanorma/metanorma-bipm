require "yaml"
require "rubocop"

# Guards the RSpec cops that were fixed in spec/ against being grandfathered
# again in .rubocop_todo.yml.
RSpec.describe RuboCop::ConfigLoader do
  let(:root) { File.expand_path("../..", __dir__) }
  let(:todo) do
    YAML.safe_load_file(File.join(root, ".rubocop_todo.yml")) || {}
  end

  fixed = %w[
    AnyInstance BeforeAfterAll DescribeClass DescribedClass InstanceVariable
    LeakyLocalVariable MultipleExpectations MultipleMemoizedHelpers
    ReceiveMessages SpecFilePathFormat VerifiedDoubles
  ]

  fixed.each do |cop|
    it "does not grandfather RSpec/#{cop} in .rubocop_todo.yml" do
      expect(todo).not_to have_key("RSpec/#{cop}")
    end
  end

  it "names only files that exist in .rubocop_todo.yml" do
    paths = todo.values.flat_map { |cfg| Array(cfg["Exclude"]) }
    missing = paths.grep_v(/\*/).reject { |p| File.exist?(File.join(root, p)) }
    expect(missing).to be_empty
  end

  it "keeps spec/ free of SpecFilePathFormat and LineLength offenses" do
    report = File.expand_path("rubocop.txt")
    status = Dir.chdir(root) do
      RuboCop::CLI.new.run(
        ["--cache", "false", "--format", "emacs", "--out", report,
         "--only", "RSpec/SpecFilePathFormat,Layout/LineLength", "spec"],
      )
    end
    expect(status).to eq(0), File.read(report)
  end

  it "leaves no stray copy of this spec under spec/rubo_cop" do
    expect(Dir.glob(File.join(root, "spec", "rubo_cop", "**", "*"))).to be_empty
  end
end
