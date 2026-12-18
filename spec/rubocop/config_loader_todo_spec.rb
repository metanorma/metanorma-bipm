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

  it "leaves no stray copy of this spec under spec/rubo_cop" do
    expect(Dir.glob(File.join(root, "spec", "rubo_cop", "**", "*"))).to be_empty
  end
end
