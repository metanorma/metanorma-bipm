# frozen_string_literal: true

require "tmpdir"
require "fileutils"
require "metanorma"
require "metanorma-bipm"
require "metanorma/bipm/document"

RSpec.describe Metanorma::Bipm::Document::Builder do
  HEADER = <<~ADOC
    = BIPM builder parity test
    :docnumber: 1
    :edition: 1
    :revdate: 2026-01-01
    :published-date: 2026-01-01
    :copyright-year: 2026
    :language: en
    :title-main-en: BIPM builder parity test
    :doctype: brochure
    :mn-document-class: bipm
    :mn-output-extensions: xml
    :local-cache-only:
  ADOC

  def compile_model(adoc, files: {})
    Dir.mktmpdir("bipm-parity-spec") do |dir|
      files.each { |name, body| File.write(File.join(dir, name), body) }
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

  it "builds an appendix included after another appendix body as a sibling annex" do
    adoc = HEADER + <<~ADOC
      [appendix]
      == Decisions of the CGPM

      Decision body.

      include::a2.adoc[]
    ADOC
    xml = compile_model(
      adoc,
      files: {
        "a2.adoc" =>
          "[[appendix2]]\n[appendix]\n== Practical realization\n\n" \
          "Appendix body.\n",
      },
    )

    expect(xml.scan("<annex ").size).to eq(2)
    decisions = xml.index("Decisions of the CGPM")
    practical = xml.index("Practical realization")
    expect(decisions).to be < practical
    # The included level-1 appendix closes the preceding annex rather than
    # nesting inside it.
    first_annex_end = xml.index("</annex>", decisions)
    expect(first_annex_end).to be < practical
  end

  it "maps header cells, column alignment, asciidoc cells, block anchors, " \
     "and parsed term markup" do
    adoc = HEADER + <<~ADOC
      [[scope]]
      == Scope

      *_Unit of force_*.:: The unit of force.

      [cols=">,^"]
      |===
      h| Factor h| Prefix
      | stem:[10^3] | kilo
      |===

      [[english_example]]
      [example]
      ====
      An example body.
      ====

      [cols="1a,4a"]
      |===
      h| Definition: | AsciiDoc cell body
      |===
    ADOC
    xml = compile_model(adoc)

    # `h|` cells are header cells, aligned by their column specification.
    expect(xml).to match(
      %r{<th [^>]*align="right"[^>]*>Factor</th>},
    )
    expect(xml).to match(
      %r{<th [^>]*align="center"[^>]*>Prefix</th>},
    )
    # An authored block anchor is the element anchor, the id is generated.
    example = xml[/<example [^>]*>/]
    expect(example).to include('anchor="english_example"')
    expect(example).to match(/id="_[0-9a-f-]{36}"/)
    # An AsciiDoc column cell wraps its inline content in a paragraph.
    expect(xml).to match(
      %r{<td [^>]*>\s*<p [^>]*>AsciiDoc cell body</p>\s*</td>},
    )
    # The parsed definition term keeps its nested emphasis.
    expect(xml).to include("<strong><em>Unit of force</em></strong>")
  end

  it "repairs literal footnotes and nested-bracket index-range markup, " \
     "and splits typed index term levels" do
    adoc = HEADER + <<~ADOC
      [[scope]]
      == Scope

      |===
      | plane angle | radian footnote:[The radian is stem:["unitsml(rad)"] = "m/m".] | 1
      |===

      The base constants ((("quantity, base"))) and ((visible, term)) are listed next index-range:joule_j-2[(((joule (stem:["unitsml(J)"]))))] here.
    ADOC
    xml = compile_model(adoc)

    # The footnote carrying a nested stem macro is a footnote, not text.
    expect(xml).not_to include("footnote:[")
    footnote = xml[/<fn [^>]*reference="a"[^>]*>.*?<\/fn>/m]
    expect(footnote).to include("The radian is")
    expect(footnote).to include("<stem ")

    # The index-range term carrying a nested stem keeps its term content.
    expect(xml).not_to include("))))]")
    expect(xml).to match(
      %r{<index to="joule_j-2"><primary>joule \(<stem },
    )

    # Quoted levels lose their quotes; comma levels split.
    expect(xml).to include("<primary>quantity, base</primary>")
    expect(xml).not_to include("“quantity, base”")
    expect(xml).to match(
      %r{<index><primary>visible</primary><secondary>term</secondary></index>},
    )
  end

  it "rebuilds a split footnote across nested markup and repeats a named " \
     "footnote reference, and nests nested list markers" do
    adoc = HEADER + <<~ADOC
      [[scope]]
      == Scope

      |===
      | plane angle | radian footnote:rad_footnote[The radian is stem:["unitsml(rad)" = "m/m"] and stem:[2pi "unitsml(rad)"].] | stem:["unitsml(rad)"] | footnote:rad_footnote[] | 1
      |===

      * Parent item

      ** Nested item

      * Second item

      ** Another nested item

      [upperalpha]
      . Ordered item

      The ion ^\+^ and stem:["Hg"^\+] here.

      . Default ordered item
    ADOC
    xml = compile_model(adoc)

    expect(xml).not_to include("footnote:")
    footnotes = xml.scan(%r{<fn [^>]*reference="a"[^>]*>.*?</fn>}m)
    expect(footnotes.size).to eq(2)
    footnotes.each do |fn|
      expect(fn).to include("The radian is")
      expect(fn).to include("<stem ")
    end

    # Top-level list items split by nested lists rejoin one outer list.
    expect(xml.scan(%r{<ul\b}).size).to eq(3)
    expect(xml).to match(
      %r{<li[^>]*>\s*<p [^>]*>Parent item</p>\s*<ul }m,
    )
    expect(xml).to match(
      %r{<li[^>]*>\s*<p [^>]*>Nested item</p>\s*</li>}m,
    )
    expect(xml).to match(
      %r{<li[^>]*>\s*<p [^>]*>Second item</p>\s*<ul }m,
    )
    expect(xml).to match(
      %r{<li[^>]*>\s*<p [^>]*>Another nested item</p>\s*</li>}m,
    )
    expect(xml).to match(
      %r{<ol [^>]*type="arabic"[^>]*>\s*<li[^>]*>\s*<p [^>]*>Default ordered item</p>}m,
    )
    # An escaped plus is the plain character in text, superscript and stem.
    expect(xml).to include("<sup>+</sup>")
    expect(xml).not_to include("\\+")
    expect(xml).not_to include('class=""')
  end

  it "keeps a styled deeper list as a sibling list and renders title emphasis" do
    adoc = HEADER + <<~ADOC
      == CCDS, 1970 (_In_ CIPM, 1970)

      ____

      [start=4]
      . Placeholder

      [upperalpha]
      .. Definitions of the mechanical units:
      .. Second item.
      ____
    ADOC
    xml = compile_model(adoc)

    expect(xml).to include("CCDS, 1970 (<em>In</em> CIPM, 1970)")
    expect(xml).to match(
      %r{</li>\s*</ol>\s*<ol [^>]*type="alphabet_upper"}m,
    )
  end

  it "keeps an opening quote after a hard line break" do
    adoc = HEADER + <<~ADOC
      == Scope

      . The SI unit of time is defined as follows: +
      "The second is the duration of stem:[9192631770] periods".
    ADOC
    xml = compile_model(adoc)

    expect(xml).to include("<br/> “The second is the duration of")
  end

  it "trims whitespace between text and a footnote" do
    adoc = HEADER + <<~ADOC
      == Scope

      Term footnote:[A note.] and named footnote:note[Another note.] then footnote:note[].
    ADOC
    xml = compile_model(adoc)

    expect(xml).not_to include(" <fn")
    expect(xml).to match(/Term<fn/)
    expect(xml).to match(/named<fn/)
  end
end
