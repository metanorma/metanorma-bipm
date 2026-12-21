require "spec_helper"

RSpec.describe Metanorma::Bipm do
  it "processes a blank document" do
    input = <<~INPUT
      #{ASCIIDOC_BLANK_HDR}
    INPUT

    output = <<~OUTPUT
      #{BLANK_HDR}
        <sections/>
      </metanorma>
    OUTPUT

    expect(strip_guid(Asciidoctor.convert(input, *OPTIONS)))
      .to be_xml_equivalent_to output
  end

  it "converts a blank document", :aggregate_failures do
    FileUtils.rm_rf("test.html")
    FileUtils.rm_rf("test.pdf")
    input = <<~INPUT
      = Document title
      Author
      :docfile: test.adoc
      :novalid:
    INPUT

    output = <<~OUTPUT
      #{BLANK_HDR}
        <sections/>
      </metanorma>
    OUTPUT

    expect(strip_guid(Asciidoctor.convert(input, *OPTIONS)))
      .to be_xml_equivalent_to output
    expect(File.exist?("test.html")).to be true
    expect(File.exist?("test.pdf")).to be true
  end
end
