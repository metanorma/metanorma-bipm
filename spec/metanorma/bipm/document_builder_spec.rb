# frozen_string_literal: true

require "tmpdir"
require "fileutils"
require "metanorma"
require "metanorma-bipm"
require "metanorma/bipm/document"

RSpec.describe Metanorma::Bipm::Document::Builder do
  HEADER = <<~ADOC
    = BIPM index test
    :docnumber: 1
    :edition: 1
    :revdate: 2026-01-01
    :published-date: 2026-01-01
    :copyright-year: 2026
    :language: en
    :title-main-en: BIPM index test
    :doctype: brochure
    :mn-document-class: bipm
    :mn-output-extensions: xml
    :local-cache-only:
  ADOC

  def compile_model(adoc)
    Dir.mktmpdir("bipm-model-spec") do |dir|
      source = File.join(dir, "document.adoc")
      File.write(source, adoc)
      out = File.join(dir, "out")
      FileUtils.mkdir_p(out)
      compiler = Metanorma::Compile.new
      compiler.compile(source, type: :bipm, extension_keys: [:xml],
                               output_dir: out, agree_to_terms: true,
                               install_fonts: false, novalid: true,
                               base_dir: dir, frontend: :model)
      expect(compiler.errors).to eq([])
      File.read(File.join(out, "document.xml"), encoding: "UTF-8")
    end
  end

  it "places the UnitsML collection ahead of presentation metadata" do
    xml = compile_model(HEADER + <<~ADOC)

      == Scope

      The scale uses stem:[1 "unitsml(m)"].
    ADOC

    expect(xml).to match(
      %r{<semantic-metadata>.*?</semantic-metadata><UnitsML.*?</UnitsML><presentation-metadata>}m,
    )
  end

  it "builds the typed index:see macro as an index cross-reference" do
    xml = compile_model(HEADER + <<~ADOC)

      == Scope

      The base units index:see["unit, base",base unit(s)] are listed.
    ADOC

    expect(xml).to include(
      '<index-xref also="false"><primary>unit, base</primary>' \
      "<target>base unit(s)</target></index-xref>",
    )
    expect(xml).to include("The base units")
    expect(xml).to include("are listed.")
    expect(xml).not_to include("index:see[")
  end

  it "keeps visible and concealed index terms typed by the source front end" do
    xml = compile_model(HEADER + <<~ADOC)

      == Scope

      Text with ((visible term)) and (((concealed term))).
    ADOC

    expect(xml).to include("visible term<index><primary>visible term</primary></index>")
    expect(xml).to include("<index><primary>concealed term</primary></index>")
    expect(xml).not_to include("concealed term</p>")
  end
end
