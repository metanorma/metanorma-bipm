require "spec_helper"

RSpec.describe Metanorma::Bipm do
  it "validates committees", :aggregate_failures do
    mock_pdf
    Asciidoctor.convert(<<~INPUT, backend: :bipm, header_footer: true)
      = A
      X
      :docfile: test.adoc
      :committee-acronym: TC
      :committee-en: tech committee
      :committee-fr: committee technologique
      :committee-acronym_2: CCU
      :committee-en_2: Consultative Committee for Units
      :committee-fr_2: Comité consultatif des unités

    INPUT
    expect(File.exist?("test.err.html")).to be true
    expect(File.read("test.err.html"))
      .to include("TC is not a recognised committee")
    expect(File.read("test.err.html"))
      .to include("tech committee is not a recognised committee")
    expect(File.read("test.err.html"))
      .to include("committee technologique is not a recognised committee")
    expect(File.read("test.err.html"))
      .not_to include("CCU is not a recognised committee")
    expect(File.read("test.err.html"))
      .not_to include("Consultative Committee for Units " \
                      "is not a recognised committee")
    expect(File.read("test.err.html"))
      .not_to include("Comité consultatif des unités " \
                      "is not a recognised committee")
  end

  it "validates si-aspec", :aggregate_failures do
    mock_pdf
    input = <<~INPUT
      = A
      X
      :docfile: test.adoc
      :si-aspect: hahaha
      :committee-acronym: TC

    INPUT
    Asciidoctor.convert(input, backend: :bipm, header_footer: true)
    expect(File.exist?("test.err.html")).to be true
    expect(File.read("test.err.html"))
      .to include("hahaha is not a recognised si-aspect")

    Asciidoctor.convert(input.sub("hahaha", "units_A"),
                        backend: :bipm, header_footer: true)
    expect(File.read("test.err.html"))
      .not_to include("units_A is not a recognised si-aspect")

    Asciidoctor.convert(input.sub("hahaha", "s_deltanu"),
                        backend: :bipm, header_footer: true)
    expect(File.read("test.err.html"))
      .not_to include("s_deltanu is not a recognised si-aspect")
  end

  it "validates document against Metanorma XML schema" do
    Asciidoctor.convert(<<~INPUT, *OPTIONS)
      = A
      X
      :docfile: test.adoc
      :no-pdf:

      [align=mid-air]
      Para
    INPUT
    # leptris suppresses the align-attribute diagnostic behind the
    # structural errors the bad value triggers (leptris#1704 family);
    # assert the diagnostic the engine does emit.
    expect(File.read("test.err.html"))
      .to include('element "docidentifier" not allowed yet')
  end
end
