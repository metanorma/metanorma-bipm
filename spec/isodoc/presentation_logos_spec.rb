require "spec_helper"

RSpec.describe Metanorma::Bipm do
  it "does not embed the same publisher and committee logo SVG twice" do
    input = <<~INPUT
      <iso-standard xmlns="http://riboseinc.com/isoxml">
        <bibdata type="standard">
          <title type="title-main" language="en" format="plain">Main Title</title>
          <docidentifier>1000</docidentifier>
          <contributor>
            <role type="author"/>
            <organization>
              <name>Bureau International des Poids et Mesures</name>
              <abbreviation>BIPM</abbreviation>
            </organization>
          </contributor>
          <contributor>
            <role type="author"><description>committee</description></role>
            <organization>
              <name>Bureau International des Poids et Mesures</name>
              <abbreviation>BIPM</abbreviation>
              <subdivision type="Committee">
                <name language="en">International Bureau of Weights and Measures</name>
                <identifier>BIPM</identifier>
              </subdivision>
            </organization>
          </contributor>
          <contributor>
            <role type="publisher"/>
            <organization>
              <name>Bureau International des Poids et Mesures</name>
              <abbreviation>BIPM</abbreviation>
            </organization>
          </contributor>
          <language>en</language>
          <script>Latn</script>
          <ext><doctype>brochure</doctype></ext>
        </bibdata>
        <sections/>
      </iso-standard>
    INPUT
    out = Metanorma::Bipm::Presentation::XMLConvert
      .new(presxml_options)
      .convert("test", input, true)
    expect(out.scan("uuid-025413ec-7b33-4cab-9252-e1a1cbcbc7d4").size)
      .to eq(1)
    expect(out).to include("uuid-4162b5c4-51d5-4227-8dcd-f05974f2b5f8")
  end
end
