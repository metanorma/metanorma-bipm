require "leptris"
require "metanorma-bipm"
require "metanorma/bipm/html"

RSpec.describe "BIPM HTML renderer" do
  def render_document(contributors = "")
    xml = <<~XML
      <metanorma xmlns="https://www.metanorma.org/ns/bipm" type="presentation">
        <bibdata>
          <title type="title-main" language="en">The International System of Units</title>
          <docidentifier type="BIPM" primary="true">BIPM SI Brochure</docidentifier>
          <docnumber>SI Brochure</docnumber>
          <language>en</language>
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
end
