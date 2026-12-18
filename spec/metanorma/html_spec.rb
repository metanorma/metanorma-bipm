require "spec_helper"
require "metanorma/bipm/html"

RSpec.describe "BIPM HTML renderer" do
  it "renders the BIPM mark in the header and cover without duplicate ids" do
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
    doc = Nokogiri::HTML(html)
    expect(doc.at_css(".header-brand svg")).not_to be_nil
    expect(doc.at_css(".cover-publishers .cover-logo svg")).not_to be_nil
    ids = doc.css("[id^='uuid-']").map { |n| n["id"] }
    expect(ids).to eq(ids.uniq)
  end
end
