require "spec_helper"

# Phase 1A of the teardown (metanorma/mxg #65): the legacy IsoDoc HTML/CSS
# assets are deleted. HTML output is Metanorma::Bipm::Html::Renderer; the
# legacy IsoDoc::HtmlConvert and WordConvert converters are gone from the
# metanorma-core presentation engine. The i18n tables and the presentation
# SVG marks move out of the legacy lib/isodoc/bipm tree.
RSpec.describe "removed legacy IsoDoc HTML and Word stack" do
  let(:root) { File.expand_path("../..", __dir__) }

  it "deletes the legacy lib/isodoc/bipm/html assets" do
    expect(File.exist?(File.join(root, "lib/isodoc/bipm/html"))).to be(false)
    expect(Dir.glob(File.join(root, "lib/isodoc/bipm/**/*.{scss,css,html}")))
      .to be_empty
  end

  it "relocates the i18n tables and presentation SVG marks" do
    %w(i18n-en.yaml i18n-fr.yaml).each do |file|
      expect(File.file?(File.join(root, "lib/metanorma/bipm/i18n", file)))
        .to be(true), file
      expect(File.exist?(File.join(root, "lib/isodoc/bipm", file)))
        .to be(false), file
    end
    expect(File.file?(File.join(root, "lib/metanorma/bipm/assets/logo",
                                "bipm-logo_full.svg"))).to be(true)
    expect(File.file?(File.join(root, "lib/metanorma/bipm/assets/si-aspect",
                                "si-circle-units_full.svg"))).to be(true)
  end

  it "leaves no legacy HTML asset reference in lib or the flavor config" do
    hits = (Dir.glob(File.join(root, "lib/**/*.rb")) +
      [File.join(root, "metanorma.yml")]).select do |f|
      File.read(f, encoding: "UTF-8").match?(
        /html_doc_path|isodoc\/bipm\/html|htmlstyle\.scss/,
      )
    end
    expect(hits).to be_empty
  end

  it "no longer defines the legacy HTML and Word converters" do
    expect([defined?(IsoDoc::HtmlConvert), defined?(IsoDoc::WordConvert),
            defined?(Metanorma::Bipm::Presentation::WordConvert)]).to all(be_nil)
  end
end
