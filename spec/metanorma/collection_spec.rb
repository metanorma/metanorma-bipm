require "spec_helper"
require "metanorma"
require "zlib"
require "nokogiri"

# Renders the fixture collection once per run, from a temporary copy of the
# sources. The top-level `coverpage:` key of collection.yml is read by
# metanorma-cli and handed to #render, so it is passed the same way here.
module BipmCollectionRender
  FIXTURES = File.expand_path("../fixtures/collection", __dir__)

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
    @root ||= render
  end

  def self.render
    root = Dir.mktmpdir("bipm-collection-")
    at_exit { FileUtils.rm_rf(root) }
    src = copy_sources(root)
    Dir.chdir(src) do
      Metanorma::Collection.parse(File.join(src, "collection.yml"))
        .render(format: %i[xml presentation html],
                output_folder: File.join(root, "out"),
                coverpage: "collection_cover.html",
                compile: { install_fonts: false })
    end
    root
  end

  def self.copy_sources(root)
    src = File.join(root, "src")
    FileUtils.cp_r(FIXTURES, src)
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
end
