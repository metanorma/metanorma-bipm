require "yaml"
require "rubocop"

# Guards the RSpec cops that were fixed in spec/ against being grandfathered
# again in .rubocop_todo.yml.
RSpec.describe RuboCop::ConfigLoader do
  let(:todo) do
    root = File.expand_path("../..", __dir__)
    YAML.safe_load_file(File.join(root, ".rubocop_todo.yml")) || {}
  end

  fixed = %w[
    AnyInstance BeforeAfterAll DescribeClass DescribedClass InstanceVariable
    LeakyLocalVariable MultipleExpectations MultipleMemoizedHelpers
    ReceiveMessages VerifiedDoubles
  ]

  it "leaves no placeholder spec under spec/rubo_cop" do
    root = File.expand_path("../..", __dir__)
    expect(Dir.glob(File.join(root, "spec", "rubo_cop", "**", "*"))).to be_empty
  end

  fixed.each do |cop|
    it "does not grandfather RSpec/#{cop} in .rubocop_todo.yml" do
      expect(todo).not_to have_key("RSpec/#{cop}")
    end
  end
end
