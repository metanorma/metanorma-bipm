require "spec_helper"
require "metanorma"
require "metanorma/core/document_html_converter"
require "zlib"
require "nokogiri"
require "yaml"

# Records every member the document HTML engine converts, so a spec can tell
# that member HTML came from it and not from the legacy IsoDoc converter.
module BipmDocumentEngineProbe
  # @return [Array<String>] input (and output) file name of each conversion
  def self.calls
    @calls ||= []
  end

  # Same arguments as DocumentHtmlConverter#convert: input_filename, file,
  # debug, output_filename.
  def convert(input_filename, *rest)
    BipmDocumentEngineProbe.calls << [input_filename, rest[2]].compact.join(" ")
    super
  end
end
Metanorma::Core::DocumentHtmlConverter.prepend(BipmDocumentEngineProbe)

# Records every converter-engine request, so a spec can fail if the
# collection surface asks for the retired legacy IsoDoc HTML engine.
module BipmLegacyEngineProbe
  def self.calls
    @calls ||= []
  end

  def resolve_converter(flavor, presxml: true, html_engine: nil, **opts)
    BipmLegacyEngineProbe.calls << [flavor, presxml, html_engine]
    super
  end
end
Metanorma::Core::Isodoc.singleton_class.prepend(BipmLegacyEngineProbe)

# Renders each fixture collection once per run, from a temporary copy of the
# sources: Collection.parse compiles each .adoc member next to its source,
# and compiled member XML must never land under spec/fixtures, where
# RoundtripHelper picks up *.xml. The top-level `coverpage:` key of
# collection.yml is read by metanorma-cli and handed to #render, so it is
# passed the same way here.
module BipmCollectionRender
  FIXTURES = File.expand_path("../fixtures/collection", __dir__)
  PROBE_FIXTURES = File.expand_path("../fixtures/bipm/collection_render",
                                    __dir__)

  def self.png_chunk(type, data)
    [data.size].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
  end

  def self.tiny_png
    ihdr = png_chunk("IHDR", [1, 1, 8, 2, 0, 0, 0].pack("NNC5"))
    idat = png_chunk("IDAT", Zlib::Deflate.deflate("\x00\xff\x00\x00".b))
    "\x89PNG\r\n\x1a\n".b + ihdr + idat + png_chunk("IEND", "".b)
  end

  # @return [String] the temporary root holding src/ and out/
  def self.root
    @root ||= render(FIXTURES)
  end

  # @return [String] the temporary root of the prefatory/final-content
  #   collection (bipm/collection_render)
  def self.probe_root
    # The embedded proceedings record is validated with Leptris. Use the
    # production adapter here so the fragment and schema use the same DOM.
    @probe_root ||= Moxml.with_config(:leptris) { render(PROBE_FIXTURES) }
  end

  def self.render(fixtures)
    root = Dir.mktmpdir("bipm-collection-")
    at_exit { FileUtils.rm_rf(root) }
    src = copy_sources(root, fixtures)
    Dir.chdir(src) do
      Metanorma::Collection.parse(File.join(src, "collection.yml"))
        .render(format: %i[xml presentation html],
                output_folder: File.join(root, "out"),
                coverpage: "collection_cover.html",
                compile: { install_fonts: false })
    end
    root
  end

  def self.copy_sources(root, fixtures)
    src = File.join(root, "src")
    FileUtils.cp_r(fixtures, src)
    FileUtils.mkdir_p(File.join(src, "images"))
    File.binwrite(File.join(src, "images", "dot.png"), tiny_png)
    src
  end
end

# Regression guard for the bilingual BIPM SI Brochure collection
# (documents-inline, coverpage, en + fr members) on the default document
# HTML engine; modelled on bipm-si-brochure sources/si-brochure/3.01.
RSpec.describe Metanorma::Collection do
  let(:root) { BipmCollectionRender.root }

  def tiny_png
    BipmCollectionRender.tiny_png
  end

  def out(*path)
    File.join(root, "out", *path)
  end

  def html_files
    Dir[out("**", "*.html")]
      .reject { |f| f.end_with?("index.html", ".err.html") }
  end

  # The member whose <body> is marked with +lang+; no file-name fallback, so a
  # member rendered in the wrong language is not found.
  def member_html(lang)
    found = html_files.select do |f|
      Nokogiri::HTML(File.read(f)).at("body")&.[]("lang") == lang
    end
    names = found.map { |f| File.basename(f) }
    expect(found.size)
      .to eq(1), "expected one member with body lang=#{lang}, got #{names}"
    found.first
  end

  # Hrefs of the links inside the paragraph holding the in-text <<xref>>,
  # leaving out the bibliography entry's own links to the same file.
  def xref_targets(html, para_id)
    para = Nokogiri::HTML(File.read(html)).at("p[id^='#{para_id}']")
    expect(para).not_to be_nil, "no #{para_id} paragraph in #{html}"
    para.css("a[href]").map { |a| File.basename(a["href"].sub(/#.*/, "")) }
  end

  it "renders the cover page with the collection title and docid",
     :aggregate_failures do
    expect(File.exist?(out("index.html"))).to be true
    index = File.read(out("index.html"))
    expect(index).to include("Mini SI Brochure Collection")
    expect(index).to include("BIPM Mini Brochure 1")
    expect(index).not_to include("{{")
  end

  it "renders one HTML file per member with the member's language",
     :aggregate_failures do
    expect(html_files.size).to eq 2
    en = member_html("en")
    fr = member_html("fr")
    expect(en).not_to eq fr
    expect(File.read(en)).to include("defined in the French edition")
    expect(File.read(fr)).to include("défini dans cette édition")
    # Each member's labels come from its own language.
    expect(File.read(en)).to include("<h1>Contents</h1>")
    expect(File.read(fr)).to include("<h1>Table des matières</h1>")
  end

  it "points the in-text cross-document xref at the sibling member's HTML",
     :aggregate_failures do
    en = member_html("en")
    fr = member_html("fr")
    expect(xref_targets(en, "sec-en")).to include(File.basename(fr))
    expect(xref_targets(fr, "sec-fr")).to include(File.basename(en))
  end

  # Collection rendering anchors each image at its member's directory and
  # embeds it as a data URI; a plain src must stay relative and resolve.
  def image_bytes(src, html)
    if src.start_with?("data:")
      src.sub(/\Adata:[^,]*;base64,/, "").unpack1("m")
    else
      expect(src).not_to start_with("/")
      path = File.expand_path(src, File.dirname(html))
      File.exist?(path) ? File.binread(path) : nil
    end
  end

  it "resolves the member image without an absolute path",
     :aggregate_failures do
    [member_html("en"), member_html("fr")].each do |html|
      srcs = File.read(html).scan(/<img[^>]* src="([^"]+)"/).flatten
      expect(srcs).not_to be_empty
      expect(srcs.map { |s| image_bytes(s, html) }).to include(tiny_png)
      expect(srcs).not_to include(a_string_including(root))
    end
  end

  it "writes collection.xml and collection.presentation.xml " \
     "with both members", :aggregate_failures do
    %w[collection.xml collection.presentation.xml].each do |name|
      expect(File.exist?(out(name))).to be true
      xml = File.read(out(name))
      expect(xml).to include("mini-brochure-en")
      expect(xml).to include("mini-brochure-fr")
      expect(xml).to include("defined in the French edition")
      expect(xml).to include("défini dans cette édition")
    end
  end

  # Flavor-level regression check (metanorma/metanorma-bipm#772): a
  # collection with prefatory and final content, a bibliography entry per
  # member and anchored links between members, rendered by the stock
  # collection pipeline with the BIPM document HTML engine.
  context "with prefatory and final content and member bibliographies" do
    let(:root) { BipmCollectionRender.probe_root }

    members = {
      "en" => { base: "brochure-en", other: "brochure-fr",
                bib_docid: "BIPM Probe Report EN",
                bib_title: "Probe metrology report in English" },
      "fr" => { base: "brochure-fr", other: "brochure-en",
                bib_docid: "BIPM Probe Report FR",
                bib_title: "Rapport de métrologie sonde en français" },
    }

    def output(name)
      Dir[out("**", name)].first
    end

    def bipm_theme
      YAML.safe_load_file(
        File.expand_path("../../lib/metanorma/bipm/themes/bipm/theme.yaml",
                         __dir__),
      )
    end

    def html_doc(path)
      Nokogiri::HTML(File.read(path, encoding: "UTF-8"))
    end

    # Docids render with non-breaking spaces, so all Unicode space folds.
    def text_of(path)
      html_doc(path).text.gsub(/[[:space:]]+/, " ")
    end

    it "distinguishes a member's draft from its revision date on the cover",
       :aggregate_failures do
      en = html_doc(output("brochure-en.html"))
      fr = html_doc(output("brochure-fr.html"))
      expect(en.at_css(".doc-number").text)
        .to end_with("(draft v3.01, 2024-08-28)")
      expect(fr.at_css(".doc-number").text)
        .to end_with("(brouillon 2024-08-28)")
      [en, fr].each do |doc|
        expect(doc.at_css(".doc-revdate")&.text).to eq("Date: 2024-08-28")
      end
    end

    it "keeps the meeting identifier and URL in the French bibliography",
       :aggregate_failures do
      doc = html_doc(output("brochure-fr.html"))
      entry = doc.at_css(".biblio-entry[id^='probe-resolution']")
      url = "https://www.bipm.org/fr/committees/cg/cgpm/7-1927/resolution-1"
      expect(entry.text.gsub(/[[:space:]]+/, " "))
        .to include("Conférence générale. CGPM RES 1 (1927). #{url}")
      expect(entry.css("a").map { |a| a["href"] }).to include(url)
    end

    def sibling_citation(lang, other)
      html_doc(output("brochure-#{lang}.html"))
        .at_css(".biblio-entry[id^='#{other}_']").text.gsub(/[[:space:]]+/, " ")
    end

    it "cites the sibling's edition, status, ISBN and update date",
       :aggregate_failures do
      english_item = sibling_citation("fr", "en")
      french_item = sibling_citation("en", "fr")
      expect(english_item).to include("First edition", "(In-force)",
                                      "ISBN 978-92-822-2272-0")
      expect(english_item).not_to include("ISBN ISBN")
      expect(french_item).to include("Première édition", "(en vigueur)")
      [english_item, french_item].each do |citation|
        expect(citation).to include("[2024-08-28]")
        expect(citation).not_to match(/month_|\(\(/)
      end
    end

    members.each do |member_lang, member|
      describe "the #{member_lang} member", **member do
        let(:member, &:metadata)
        let(:html) { output("#{member[:base]}.html") }

        # The in-text <<xref,anchor=...>> to the other member.
        let(:link) do
          html_doc(html).css("a[href]").map { |a| a["href"] }
            .find { |href| href.start_with?("#{member[:other]}.html#") }
        end

        it "has XML, presentation XML and HTML output", :aggregate_failures do
          expect(output("#{member[:base]}.xml")).not_to be_nil
          expect(output("#{member[:base]}.presentation.xml")).not_to be_nil
          expect(html).not_to be_nil
        end

        # Matched on the full output path under this render's root: the
        # other fixture collection has members with the same file names,
        # and its conversions land in the same shared probe list.
        it "gets its HTML from the document engine", :aggregate_failures do
          html_path = out("#{member[:base]}.html") # renders the collection
          expect(BipmDocumentEngineProbe.calls)
            .to include(a_string_ending_with(" #{html_path}"))
          expect(File.read(html_path)).to include("MetanormaReader")
          expect(File.read(html_path)).to include("toc-sidebar")
        end

        it "renders its bibliography entry", :aggregate_failures do
          expect(text_of(html)).to include(member[:bib_docid])
          expect(text_of(html)).to include(member[:bib_title])
        end

        it "links to the other member with a relative link that resolves",
           :aggregate_failures do
          expect(link).not_to be_nil
          expect(link).not_to match(%r{\A(?:[a-z][a-z0-9+.-]*:|/)}i)
          target = File.expand_path(link.split("#", 2).first,
                                    File.dirname(html))
          expect(File.exist?(target)).to be true
        end

        # The fragment must name an element of the target member, not just
        # the file: a dangling #anchor lands at the top of the page.
        # `pending`, not `skip`: the example still runs, and fails the build
        # once metanorma rewrites cross-member anchors, so the mark is
        # removed then.
        it "links to an anchor that exists in the other member" do
          pending "metanorma Collection::Renderer#update_anchors1 bug: " \
                  "upstream issue not filed yet; issue text in PR body"
          path, fragment = link.split("#", 2)
          target = File.expand_path(path, File.dirname(html))
          expect(html_doc(target).at_css("[id='#{fragment}']"))
            .not_to be_nil, "#{link}: no id=#{fragment} in #{path}"
        end

        # Checked against the BIPM theme's own font stack and font URL: a
        # generic font name such as "Times New Roman" is also in metanorma's
        # stock theme, so it cannot tell the BIPM styling from the default.
        it "carries the BIPM styling", :aggregate_failures do
          doc = html_doc(html)
          stylesheets = doc.css("link[rel='stylesheet']").map { |l| l["href"] }
          expect(stylesheets).to include(bipm_theme["font_url"])
          expect(doc.css("style").map(&:text).join)
            .to include("--font-body: #{bipm_theme['font_body']};")
        end
      end
    end

    describe "the collection cover page" do
      let(:cover) { text_of(out("index.html")) }

      it "carries the collection title in both languages",
         :aggregate_failures do
        expect(cover).to include("The Probe System of Units")
        expect(cover).to include("Le Système d’unités sonde")
      end

      it "carries the prefatory and final content", :aggregate_failures do
        expect(cover)
          .to include("Prefatory probe text for the bilingual brochure.")
        expect(cover)
          .to include("Final probe text for the bilingual brochure.")
      end

      it "renders without the legacy IsoDoc HTML engine",
         :aggregate_failures do
        BipmCollectionRender.probe_root # renders the collection
        expect(defined?(IsoDoc::HtmlConvert)).to be_nil
        expect(BipmLegacyEngineProbe.calls.map { |c| c[2] })
          .not_to include(:isodoc)
        expect do
          Metanorma::Core::Flavors.engine_for(
            :bipm, kind: :html_engine, override: :isodoc
          )
        end.to raise_error(ArgumentError)
      end
    end
  end
end
