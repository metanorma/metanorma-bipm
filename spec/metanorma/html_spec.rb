require "leptris"
require "metanorma-bipm"
require "metanorma/bipm/html"

RSpec.describe "BIPM HTML renderer" do
  def render_document(contributors = "", language: "en",
                      title: "The International System of Units")
    xml = <<~XML
      <metanorma xmlns="https://www.metanorma.org/ns/bipm" type="presentation">
        <bibdata>
          <title type="title-main" language="en">#{title}</title>
          <docidentifier type="BIPM" primary="true">BIPM SI Brochure</docidentifier>
          <docnumber>SI Brochure</docnumber>
          <language>#{language}</language>
          <script>Latn</script>
          <contributor>
            <role type="publisher"/>
            <organization>
              <name>Bureau International des Poids et Mesures</name>
              <abbreviation>BIPM</abbreviation>
            </organization>
          </contributor>
          #{contributors}
          <ext><doctype>brochure</doctype></ext>
        </bibdata>
        <sections>
          <clause id="c"><title>Scope</title><p>Body.</p></clause>
        </sections>
      </metanorma>
    XML
    root = Metanorma::Bipm::Document::Root.from_xml(xml)
    html = Metanorma::Bipm::Html::Renderer.new.generate_full_document(
      root, theme: Metanorma::Html::Theme.load(:bipm),
    )
    Leptris::HTML.parse(html)
  end

  it "keeps a formula in the cover title and in the page title",
     :aggregate_failures do
    math = '<math xmlns="http://www.w3.org/1998/Math/MathML"><mi>k</mi></math>'
    doc = render_document(
      title: "The number <stem type=\"MathML\">#{math}" \
             "<asciimath>k</asciimath></stem> &amp; more",
    )
    cover = doc.at_css(".cover-title span")
    expect(cover.css("math mi").map(&:text)).to eq ["k"]
    expect(cover.text.gsub(/\s+/, " ").strip).to eq "The number k & more"
    expect(doc.at_css("title").text.strip).to eq "The number k & more"
  end

  it "renders the BIPM mark in the header and cover without duplicate ids",
     :aggregate_failures do
    doc = render_document
    expect(doc.at_css(".header-brand svg")).not_to be_nil
    expect(doc.at_css(".cover-publishers .cover-logo svg")).not_to be_nil
    ids = doc.css("[id^='uuid-']").map { |n| n["id"] }
    expect(ids).to eq(ids.uniq)
    expect(doc.at_css(".title-section").text).not_to include("Authorized:")
  end

  it "lists authorizing organizations together on the cover" do
    doc = render_document(<<~XML)
      <contributor>
        <role type="authorizer"/>
        <organization><name>JCTLM Executive</name></organization>
      </contributor>
      <contributor>
        <role type="authorizer"/>
        <organization><name>Research &amp; Development</name></organization>
      </contributor>
    XML
    expect(doc.css(".title-section .coverpage-tc-name").map(&:text))
      .to eq(["Authorized: JCTLM Executive, Research & Development"])
  end

  def authorizer_line(names, language: "en")
    doc = render_document(<<~XML, language: language)
      <contributor>
        <role type="authorizer"/>
        <organization>#{names}</organization>
      </contributor>
    XML
    doc.at_css(".title-section .coverpage-tc-name")&.text
  end

  it "selects the authorizer name in the document language" do
    names = <<~XML
      <name language="fr">Directoire</name>
      <name language="en">Executive</name>
    XML
    expect(authorizer_line(names)).to eq("Authorized: Executive")
  end

  it "falls back to the first name when the document language is absent" do
    names = <<~XML
      <name language="fr">Directoire</name>
      <name language="de">Vorstand</name>
    XML
    expect(authorizer_line(names)).to eq("Authorized: Directoire")
  end

  it "selects a localized variant inside an authorizer name" do
    names = <<~XML
      <name>
        <variant language="en">Executive</variant>
        <variant language="fr">Directoire</variant>
      </name>
    XML
    expect(authorizer_line(names, language: "fr")).to eq("Autorisé: Directoire")
  end
end
