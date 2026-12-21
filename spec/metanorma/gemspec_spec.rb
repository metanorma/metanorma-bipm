require "rubygems"
require "metanorma/bipm/version"

# Checks metanorma-bipm.gemspec.
RSpec.describe Metanorma::Bipm do
  let(:root) { File.expand_path("../..", __dir__) }
  let(:gemspec) do
    Dir.chdir(root) do
      Gem::Specification.load(File.join(root, "metanorma-bipm.gemspec"))
    end
  end

  it "lists the library files" do
    expect(gemspec.files).to include("lib/metanorma-bipm.rb")
  end

  it "ships no scratch, tmp or spec files" do
    leaked = gemspec.files.grep(%r{\A(?:scratch|tmp|spec)/})
    expect(leaked).to be_empty
  end
end
