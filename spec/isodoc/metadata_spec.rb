require "spec_helper"

<<~XML
  <image src="" mimetype="image/svg+xml">
  #{File.read('./lib/metanorma/bipm/assets/logo/bipm-logo_full.svg').sub(
    '<?xml version="1.0" encoding="UTF-8"?>', ''
  ).sub('<svg ', '<svg preserveaspectratio="xMidYMin slice" ')}
  </image>
XML

RSpec.describe Metanorma::Bipm do
  it "processes dates in Presentation XML" do
    input = <<~INPUT
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm">
      <bibdata type="standard">
      <date type="published">2021-04</date>
      </bibdata>
      </bipm-standard>
    INPUT
    output = <<~OUTPUT
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm" type="presentation">
      <bibdata type="standard">
      <date type="published">2021-04</date>
      <date type='published' format='ddMMMyyyy'>April 2021</date>
      </bibdata>
      </bipm-standard>
    OUTPUT
    stripped_presxml =
      strip_guid(Metanorma::Bipm::Presentation::XMLConvert.new(presxml_options)
      .convert("test", input, true))
        .gsub(%r{<localized-strings>.*</localized-strings>}m, "")
    expect(stripped_presxml).to be_xml_equivalent_to output
  end

  it "inserts part in appendix title", :aggregate_failures do
    input = <<~INPUT
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm">
      <bibdata>
      <title type="title-main" language="en">Maintitle</title>
      <title type="title-part" language="en">Parttitle</title>
      <title type="title-main" language="fr">Titrechef</title>
      <title type="title-part" language="fr">Titrepartie</title>
      <ext>
      <structuredidentifier>
      <part>3</part>
      </structuredidentifier>
      </ext>
      </bibdata>
      </bipm-standard>
    INPUT

    output = <<~OUTPUT
      <bipm-standard xmlns='https://open.ribose.com/standards/bipm' type='presentation'>
        <bibdata>
           <title type='title-main' language='en'>Maintitle</title>
           <title type='title-part' language='en'>Parttitle</title>
           <title type='title-part-with-numbering' language='en'>Part 3: Parttitle</title>
           <title type='title-main' language='fr'>Titrechef</title>
           <title type='title-part' language='fr'>Titrepartie</title>
           <title type='title-part-with-numbering' language='fr'>Partie 3&#xA0;: Titrepartie</title>
          <ext>
            <structuredidentifier>
              <part>3</part>
            </structuredidentifier>
          </ext>
        </bibdata>
      </bipm-standard>
    OUTPUT

    expect(strip_guid(Metanorma::Bipm::Presentation::XMLConvert
      .new(presxml_options)
      .convert("test", input, true)
      .gsub(%r{<localized-strings>.*</localized-strings>}m, "")))
      .to be_xml_equivalent_to output

    input = <<~INPUT
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm">
      <bibdata>
      <title type="title-main" language="en">Maintitle</title>
      <title type="title-part" language="en">Parttitle</title>
      <title type="title-main" language="fr">Titrechef</title>
      <title type="title-part" language="fr">Titrepartie</title>
      </bibdata>
      </bipm-standard>
    INPUT

    output = <<~OUTPUT
      <bipm-standard xmlns='https://open.ribose.com/standards/bipm' type='presentation'>
        <bibdata>
          <title type='title-main' language='en'>Maintitle</title>
          <title type='title-part' language='en'>Parttitle</title>
          <title type='title-main' language='fr'>Titrechef</title>
          <title type='title-part' language='fr'>Titrepartie</title>
        </bibdata>
      </bipm-standard>
    OUTPUT

    expect(strip_guid(Metanorma::Bipm::Presentation::XMLConvert
      .new(presxml_options)
      .convert("test", input, true)
      .gsub(%r{<localized-strings>.*</localized-strings>}m, "")))
      .to be_xml_equivalent_to output
  end

  it "internationalises document identifier", :aggregate_failures do
    input = <<~INPUT
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm">
      <bibdata>
      <docidentifier type="BIPM">BIPM 2 3 4 5 6</docidentifier>
      <docidentifier type="BIPM-parent-document">BIPM 2</docidentifier>
      <title type="title-main" language="en">Maintitle</title>
      <ext>
      <structuredidentifier>
      <appendix>3</appendix>
      <annexid>4</annexid>
      <part>5</part>
      <subpart>6</subpart>
      </structuredidentifier>
      </ext>
      </bibdata>
      </bipm-standard>
    INPUT

    output = <<~OUTPUT
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm" type="presentation">
         <bibdata>
            <docidentifier type="BIPM">BIPM 2 3 4 5 6</docidentifier>
            <docidentifier type="BIPM-parent-document">BIPM 2</docidentifier>
            <docidentifier type="BIPM" language="fr">BIPM 2 Annexe 3 Appendice 4 Partie 5 Partie de sub 6</docidentifier>
            <docidentifier type="BIPM" language="en">BIPM 2 Annex 3 Appendix 4 Part 5 Sub-part 6</docidentifier>
            <title type="title-main" language="en">Maintitle</title>
            <ext>
               <structuredidentifier>
                  <appendix>3</appendix>
                  <annexid>4</annexid>
                  <part>5</part>
                  <subpart>6</subpart>
               </structuredidentifier>
            </ext>
         </bibdata>
      </bipm-standard>
    OUTPUT

    expect(strip_guid(Metanorma::Bipm::Presentation::XMLConvert
      .new(presxml_options)
      .convert("test", input, true)
      .gsub(%r{<localized-strings>.*</localized-strings>}m, "")))
      .to be_xml_equivalent_to output

    input = input.sub("</bibdata>", <<~XML)
      </bibdata><metanorma-extension><presentation-metadata><document-scheme>2019</document-scheme></presentation-metadata></metanorma-extension>
    XML

    output = <<~OUTPUT
          <bipm-standard xmlns="https://open.ribose.com/standards/bipm" type="presentation">
             <bibdata>
                <docidentifier type="BIPM">BIPM 2 3 4 5 6</docidentifier>
                <docidentifier type="BIPM-parent-document">BIPM 2</docidentifier>
                <docidentifier type="BIPM" language="fr">BIPM 2 Annexe 3 Annexe 4 Partie 5 Partie de sub 6</docidentifier>
                 <docidentifier type="BIPM" language="en">BIPM 2 Appendix 3 Annex 4 Part 5 Sub-part 6</docidentifier>
                <title type="title-main" language="en">Maintitle</title>
                <ext>
                   <structuredidentifier>
                      <appendix>3</appendix>
                      <annexid>4</annexid>
                      <part>5</part>
                      <subpart>6</subpart>
                   </structuredidentifier>
                </ext>
             </bibdata>
                <metanorma-extension>
         <presentation-metadata>
            <document-scheme>2019</document-scheme>
         </presentation-metadata>
      </metanorma-extension>
          </bipm-standard>
    OUTPUT

    expect(strip_guid(Metanorma::Bipm::Presentation::XMLConvert
      .new(presxml_options)
      .convert("test", input, true)
      .gsub(%r{<localized-strings>.*</localized-strings>}m, "")))
      .to be_xml_equivalent_to output
  end
end
