require "spec_helper"
require "fileutils"
require "tmpdir"
require "metanorma/core/document_html_converter"

# Flavor-level regression check for the BIPM collection path
# (metanorma/metanorma-bipm#772): a bilingual brochure collection shaped
# like SI Brochure 3.01 goes through the stock Metanorma::Collection
# pipeline, and its members are rendered by the BIPM document HTML engine.
RSpec.describe "BIPM collection rendering" do
  fixture_dir = File.expand_path("../fixtures/bipm/collection_render",
                                 __dir__)
  members = { "en" => "brochure-en", "fr" => "brochure-fr" }

  before(:all) do
    # Collection.parse compiles each .adoc member next to its source, so
    # the fixture is rendered from a copy: compiled member XML must never
    # land under spec/fixtures, where RoundtripHelper picks up *.xml.
    @workdir = Dir.mktmpdir("bipm-collection-")
    src = File.join(@workdir, "src")
    FileUtils.cp_r(fixture_dir, src)
    @out = File.join(@workdir, "out")
    @engine_calls = []
    RSpec::Mocks.with_temporary_scope do
      allow_any_instance_of(Metanorma::Core::DocumentHtmlConverter)
        .to receive(:convert).and_wrap_original do |m, *args|
          @engine_calls << args.values_at(0, 3).compact.join(" ")
          m.call(*args)
        end
      Metanorma::Collection.parse(File.join(src, "collection.yml"))
        .render(format: %i[xml presentation html], output_folder: @out,
                compile: { install_fonts: false })
    end
  end

  after(:all) { FileUtils.rm_rf(@workdir) }

  def output(name)
    Dir[File.join(@out, "**", name)].first
  end

  def html_doc(path)
    Nokogiri::HTML(File.read(path, encoding: "UTF-8"))
  end

  def text_of(path)
    html_doc(path).text.gsub(/\s+/, " ")
  end

  members.each do |lang, base|
    describe "the #{lang} member" do
      let(:html) { output("#{base}.html") }

      it "has XML, presentation XML and HTML output" do
        expect(output("#{base}.xml")).not_to be_nil
        expect(output("#{base}.presentation.xml")).not_to be_nil
        expect(html).not_to be_nil
      end

      it "gets its HTML from the document engine" do
        expect(@engine_calls).to include(a_string_including(base))
      end

      it "renders its bibliography entry" do
        expect(text_of(html)).to include("Probe Report #{lang.upcase}")
        expect(text_of(html)).to include(
          { "en" => "Probe metrology report in English",
            "fr" => "Rapport de métrologie sonde en français" }[lang],
        )
      end

      it "links to the other member with a relative link that resolves" do
        other = members.values.find { |m| m != base }
        link = html_doc(html).css("a[href]").map { |a| a["href"] }
          .find { |href| href.include?("#{other}.html") }
        expect(link).not_to be_nil
        expect(link).not_to match(%r{\A(?:[a-z][a-z0-9+.-]*:|/)}i)
        path, fragment = link.split("#", 2)
        target = File.expand_path(path, File.dirname(html))
        expect(File.exist?(target)).to be true
        unless fragment.nil? || fragment.empty?
          anchor = "[id='#{fragment}'], [name='#{fragment}']"
          expect(html_doc(target).at(anchor)).not_to be_nil
        end
      end

      it "carries the BIPM styling" do
        doc = html_doc(html)
        expect(doc.at("style, link[rel='stylesheet']")).not_to be_nil
        fonts = ["Crimson Pro", "Times New Roman", "STIX"]
        expect(fonts.any? { |f| doc.to_html.include?(f) }).to be true
      end
    end
  end

  describe "the collection cover page" do
    let(:cover) { text_of(File.join(@out, "index.html")) }

    it "carries the collection title in both languages" do
      expect(cover).to include("The Probe System of Units")
      expect(cover).to include("Le Système d’unités sonde")
    end

    it "carries the prefatory and final content" do
      expect(cover)
        .to include("Prefatory probe text for the bilingual brochure.")
      expect(cover).to include("Final probe text for the bilingual brochure.")
    end
  end
end
