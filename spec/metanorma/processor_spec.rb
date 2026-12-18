require "spec_helper"

RSpec.describe Metanorma::Bipm::Processor do
  let(:registry) { Metanorma::Registry.instance }
  let(:processor) do
    registry.register(described_class)
    registry.find_processor(:bipm)
  end

  it "registers against metanorma" do
    expect(processor).not_to be_nil
  end

  it "registers output formats against metanorma" do
    expected = "[[:html, \"html\"], [:pdf, \"pdf\"], " \
               "[:presentation, \"presentation.xml\"], [:rxl, \"rxl\"], " \
               "[:xml, \"xml\"]]"
    expect(processor.output_formats.sort.to_s).to eq(expected)
  end

  it "registers version against metanorma" do
    expect(processor.version.to_s).to match(%r{^Metanorma::Bipm })
  end

  it "generates IsoDoc XML from a blank document" do
    input = <<~INPUT
      #{ASCIIDOC_BLANK_HDR}
    INPUT

    output = <<~OUTPUT
      #{BLANK_HDR}
        <sections/>
      </metanorma>
    OUTPUT

    expect(strip_guid(processor
      .input_to_isodoc(input, nil)))
      .to be_xml_equivalent_to strip_guid(output)
  end
end
