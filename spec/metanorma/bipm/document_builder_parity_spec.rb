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

  it "omits index terms from a repeated named footnote" do
    adoc = HEADER + <<~ADOC
      == Scope

      The radian footnote:rad[An ((angle)) unit.] and again footnote:rad[].
    ADOC
    xml = compile_model(adoc)
    footnotes = xml.scan(%r{<fn[^>]*>.*?</fn>}m)

    expect(footnotes.size).to eq(2)
    expect(footnotes.first).to include("<index>")
    expect(footnotes.last).not_to include("<index>")
    expect(footnotes.last).not_to include("angle")
  end

  it "reuses a named footnote repeated in table cells" do
    adoc = HEADER + <<~ADOC
      == Scope

      [cols="1,1"]
      |===
      | néper footnote:note-h[Le note.] | stem:[Np]
      | bel footnote:note-h[] | stem:[B]
      |===
    ADOC
    xml = compile_model(adoc)
    footnotes = xml.scan(%r{<fn[^>]*>.*?</fn>}m)

    expect(footnotes.size).to eq(2)
    expect(footnotes.map { |fn| fn[/reference="([^"]+)"/, 1] }.uniq.size)
      .to eq(1)
    expect(footnotes.last).to include("Le note.")
  end

  it "decodes entities in an index term's comma-separated levels" do
    adoc = HEADER + <<~ADOC
      == Scope

      The permeability (((constante, magnétique&#44; perméabilité du vide))).
    ADOC
    xml = compile_model(adoc)

    expect(xml).to include(
      "<secondary>magnétique, perméabilité du vide</secondary>",
    )
    expect(xml).not_to include("&amp;#44;")
  end

  it "adds the appendix identifier, parent document identifier and prefix titles" do
    adoc = <<~ADOC
      = Annex test
      :docnumber: JCTML-EC-07
      :revdate:
      :language: en
      :title-main-en: Main title
      :title-appendix-en: Annex title
      :appendix-id: II
      :partnumber: 1
      :doctype: meeting-report
      :mn-document-class: bipm
      :mn-output-extensions: xml
      :local-cache-only:
    ADOC
    xml = compile_model(adoc)

    expect(xml).to include(">BIPM JCTML-EC-07-1 AII<")
    expect(xml).to include(%(type="BIPM-parent-document">BIPM JCTML-EC-07<))
    expect(xml).to include(%(type="title-appendix-prefix">Appendix\u00a0II<))
    expect(xml).to include(%(type="title-part-prefix">Part\u00a01<))
    expect(xml).to include(%(type="title-part-prefix">Partie\u00a01<))
    expect(xml).to match(
      /<date type="updated"\s*\/>|<date type="updated"><\/date>/,
    )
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

  it "builds figure anchors, caption markup and the unnumbered block option" do
    adoc = HEADER + <<~ADOC
      == Scope

      [[fig1]]
      .^1^H spectrum of _ZEN_
      image::spectrum.png[]

      [%unnumbered]
      .Caption of the unnumbered figure
      image::diagram.png[]

      image::plain.png[]
    ADOC
    xml = compile_model(adoc)

    # The authored anchor is the figure's anchor; the figure and its image
    # carry distinct generated ids.
    anchored = xml[/<figure [^>]*anchor="fig1"[^>]*>/]
    expect(anchored).to match(/id="_[0-9a-f-]{36}"/)
    expect(anchored).not_to include('id="fig1"')
    figure = xml[%r{<figure [^>]*anchor="fig1".*?</figure>}m]
    image = figure[/<image [^>]*>/]
    expect(image).to match(/id="_[0-9a-f-]{36}"/)
    expect(image).not_to include('id="fig1"')

    # The caption parses its inline markup.
    expect(figure).to include("<sup>1</sup>H spectrum of <em>ZEN</em>")

    # The captioned `[%unnumbered]` figure is unnumbered; the figure without
    # a caption or the option is neither unnamed-unnumbered nor named.
    unnamed = xml.scan(/<figure [^>]*unnumbered="true"[^>]*>.*?<\/figure>/m)
    expect(unnamed.size).to eq(1)
    expect(unnamed.first).to include("Caption of the unnumbered figure")
  end

  it "builds table captions, headers, unnumbered tables and cell lists" do
    adoc = HEADER + <<~ADOC
      == Scope

      [[table1]]
      .Acquisition parameters for ^1^H analyses
      |===
      h| Parameter h| Value

      | Factor | 2
      |===

      [[table2]]
      [cols="^,^,^"]
      |===
      h| Solvent h| Value +
      stem:[(k=2)] h| Note

      h| Water | 1 | 2
      |===

      [%unnumbered]
      |===
      | Common Name: h| Zearalenone
      |===

      |===
      | *Mobile phase:* 2+a|
      . acetonitrile:H~2~O = 40:60
      . acetonitrile
      |===

      |===
      | (R)-ZEN
      |===
    ADOC
    xml = compile_model(adoc)

    # The table caption parses its inline markup.
    expect(xml).to match(
      %r{<name id="_[0-9a-f-]{36}">Acquisition parameters for <sup>1</sup>H analyses</name>},
    )

    # The implicit header row is read only when the line after the table's
    # first content line is blank: the first table takes the header, the
    # continued first row of the second table stays in the body.
    expect(xml.scan("<thead").size).to eq(1)
    table2 = xml[%r{<table [^>]*anchor="table2".*?</table>}m]
    expect(table2).not_to include("<thead")

    # An unnamed table without the block option is not unnumbered; the
    # `[%unnumbered]` table is.
    table2_open = xml[/<table [^>]*anchor="table2"[^>]*>/]
    expect(table2_open).not_to include("unnumbered")
    expect(xml.scan(/<table [^>]*unnumbered="true"/).size).to eq(1)

    # The AsciiDoc cell holding a list parses it into an ordered list.
    expect(xml).to match(
      %r{<ol [^>]*type="arabic"[^>]*>\s*<li[^>]*>\s*<p[^>]*>acetonitrile:H<sub>2</sub>O = 40:60</p>\s*</li>\s*<li[^>]*>}m,
    )

    # The AsciiDoc replacement characters apply to the cell's text runs.
    expect(xml).to include("®-ZEN")
    expect(xml).not_to include("(R)-ZEN")
  end

  it "types a Scope clause and keeps the authored annex obligation" do
    adoc = HEADER + <<~ADOC
      == Scope

      Scope body.

      [appendix,obligation=informative]
      == Appendix

      Appendix body.
    ADOC
    xml = compile_model(adoc)

    expect(xml).to match(/<clause [^>]*type="scope"[^>]*>/)
    annex = xml[/<annex [^>]*>/]
    expect(annex).to include('obligation="informative"')
  end

  it "builds the preamble foreword, the preface elements and the terms section" do
    adoc = HEADER + <<~ADOC
      .Preface

      Preamble text.

      == Acknowledgements

      Early thanks.

      [abstract]
      == Abstract

      Abstract text.

      [preface]
      == Executive summary

      Summary text.

      == Introduction

      Intro text.

      == Acknowledgements

      Late thanks.

      == Scope

      Scope text.

      == Terms and definitions

      Term:: Definition text.
    ADOC
    xml = compile_model(adoc)

    preface = xml[%r{<preface>.*?</preface>}m]
    expect(preface).to match(
      %r{<abstract [^>]*><title[^>]*>Abstract</title>.*Abstract text\.}m,
    )
    expect(preface).to match(
      %r{<foreword [^>]*obligation="informative"[^>]*><title[^>]*>Foreword</title>.*Preamble text\.}m,
    )
    expect(preface).to match(
      %r{<acknowledgements [^>]*obligation="informative"[^>]*><title[^>]*>Acknowledgements</title>.*Early thanks\.}m,
    )
    expect(preface).to match(
      %r{<executivesummary [^>]*obligation="informative"[^>]*><title[^>]*>Executive summary</title>.*Summary text\.}m,
    )
    expect(preface.index("<abstract")).to be < preface.index("<foreword")
    expect(preface.index("<foreword")).to be <
      preface.index("<acknowledgements")

    # The later Acknowledgements section is a plain clause.
    expect(xml.scan("<acknowledgements").size).to eq(1)
    expect(xml).to match(
      %r{<clause [^>]*><title[^>]*>Acknowledgements</title>},
    )
    expect(xml).to match(%r{<clause [^>]*><title[^>]*>Introduction</title>})
    expect(xml).to match(
      %r{<clause [^>]*type="scope"[^>]*><title[^>]*>Scope</title>},
    )

    # The terms section is the terms element, opening with the no-terms
    # boilerplate the legacy terms cleanup inserts.
    expect(xml).to match(
      %r{<terms [^>]*obligation="normative"[^>]*><title[^>]*>Terms and definitions</title><p [^>]*>No terms and definitions are listed in this document\.</p><dl }m,
    )
  end

  it "renumbers bibliography entries and updates their content citations" do
    adoc = HEADER + <<~ADOC
      == Scope

      Text <<ref1>> and <<ref2>>.

      [bibliography]
      == References

      * [[[ref1,1]]], First entry
      * [[[ref2,1]]], Second entry
    ADOC
    xml = compile_model(adoc)

    expect(xml).to match(
      /<eref[^>]*bibitemid="ref1"[^>]*citeas="\[1\]"|<eref[^>]*citeas="\[1\]"[^>]*bibitemid="ref1"/,
    )
    expect(xml).to match(
      /<eref[^>]*bibitemid="ref2"[^>]*citeas="\[2\]"|<eref[^>]*citeas="\[2\]"[^>]*bibitemid="ref2"/,
    )
    expect(xml).to match(
      %r{<bibitem[^>]*anchor="ref2"[^>]*>.*?<docidentifier type="metanorma">\[2\]</docidentifier>}m,
    )
  end

  it "keeps an authored empty affiliation as an empty organization" do
    adoc = <<~ADOC
      = Affiliation parity test
      :docnumber: 1
      :revdate: 11-1974
      :fullname: Jörg W. Müller
      :affiliation:
      :language: en
      :title-main-en: Affiliation parity test
      :doctype: working-party-note
      :mn-document-class: bipm
      :mn-output-extensions: xml
      :local-cache-only:
    ADOC
    xml = compile_model(adoc)

    expect(xml).to include("<completename>Jörg W. Müller</completename>")
    expect(xml).to match(
      %r{<affiliation>\s*<organization(\s*/>|>\s*</organization>)\s*</affiliation>},
    )
    expect(xml).to include("<date type=\"updated\"><on>11-1974</on></date>")
  end

  it "parses a definition list inside an asciidoc table cell" do
    adoc = HEADER + <<~ADOC
      == Scope

      [cols="1a"]
      |===
      | Combined Uncertainty :: 0.00058
      |===
    ADOC
    xml = compile_model(adoc)

    expect(xml).to include("<dl")
    expect(xml).to include("Combined Uncertainty")
    expect(xml).to include("0.00058")
    expect(xml).not_to include("Combined Uncertainty :: 0.00058")
  end

  it "keeps inline markup in a table-cell definition list" do
    adoc = HEADER + <<~ADOC
      == Scope

      [cols="1a"]
      |===
      | Purity of BTMFBA :: stem:[d_4]
      |===
    ADOC
    xml = compile_model(adoc)

    expect(xml).to match(%r{<dt[^>]*>Purity of BTMFBA</dt>})
    expect(xml).to match(%r{<dd[^>]*><p[^>]*><stem })
    expect(xml).not_to include("stem:[d_4]")
  end

  it "recovers rowspan cell specifiers carrying vertical alignment" do
    adoc = HEADER + <<~ADOC
      == Scope

      [cols="<,^,^"]
      |===
      | A | B .2+.^| C .2+.<| D
      | E | F
      |===

      [cols="^,^"]
      |===
      | plain .2+.^h| Header | bottom
      | bottom2
      |===
    ADOC
    xml = compile_model(adoc)

    expect(xml).not_to include(".2+")
    expect(xml).to match(
      /<td[^>]*rowspan="2"[^>]*valign="middle"|<td[^>]*valign="middle"[^>]*rowspan="2"/,
    )
    expect(xml).to match(
      /<td[^>]*rowspan="2"[^>]*valign="top"|<td[^>]*valign="top"[^>]*rowspan="2"/,
    )
    expect(xml).to match(
      /<th[^>]*rowspan="2"[^>]*valign="middle"[^>]*>Header<\/th>|<th[^>]*valign="middle"[^>]*rowspan="2"[^>]*>Header<\/th>/,
    )
  end

  it "keeps a formula block's subsequence" do
    adoc = HEADER + <<~ADOC
      == Scope

      [[eq1a]]
      [stem,subsequence=A]
      ++++
      ii(R) = 1
      ++++
    ADOC
    xml = compile_model(adoc)

    expect(xml).to match(/<formula[^>]*anchor="eq1a"[^>]*subsequence="A"/)
  end

  it "aligns table cells by their position in the row after a colspan" do
    adoc = HEADER + <<~ADOC
      == Scope

      [cols="<,<,^,^,^"]
      |===
      2+| Radiation quality | 10 | 30 | 50
      |===
    ADOC
    xml = compile_model(adoc)
    cells = xml.scan(%r{<td [^>]*>.*?</td>}m)

    expect(cells[0]).to include('colspan="2"')
    expect(cells[0]).to match(/align="left"/)
    expect(cells[1]).to match(/align="left"/)
    expect(cells[2]).to match(/align="center"/)
    expect(cells[3]).to match(/align="center"/)
  end

  it "inherits an appendix's informative obligation in its subsections" do
    adoc = HEADER + <<~ADOC
      [appendix, obligation=informative]
      == Form

      === Part A

      ==== Sub part

      Text.
    ADOC
    xml = compile_model(adoc)

    expect(xml).to match(/<annex[^>]*obligation="informative"/)
    expect(xml).to match(
      %r{<clause[^>]*obligation="informative"[^>]*><title[^>]*>Part A</title>},
    )
    expect(xml).to match(
      %r{<clause[^>]*obligation="informative"[^>]*><title[^>]*>Sub part</title>},
    )
  end

  it "renders a bibliographic stem as stem markup" do
    adoc = HEADER + <<~ADOC
      == Scope

      Text <<ref1>>.

      [bibliography]
      == References

      * [[[ref1,1]]], Entry with stem:[d_4] value
    ADOC
    xml = compile_model(adoc)
    formatted = xml[%r{<formattedref[^>]*>.*?</formattedref>}m]

    expect(formatted).to include("<stem ")
    expect(formatted).not_to include("stem:[d_4]")
  end

  it "numbers bibliography entry footnotes against the body footnotes" do
    adoc = HEADER + <<~ADOC
      == Scope

      Body footnote:f1[Bureau note] and another footnote:f2[Other note].

      [bibliography]
      == References

      * [[[ref1,1]]], Entry with footnote:f3[Bureau note] and footnote:f4[New note].
    ADOC
    xml = compile_model(adoc)
    body = xml[/<sections.*?<\/sections>/m] || xml
    formatted = xml[%r{<formattedref[^>]*>.*?</formattedref>}m]
    body_refs = body.scan(/<fn [^>]*reference="([^"]+)"/).flatten
    ref_refs = formatted.scan(/<fn [^>]*reference="([^"]+)"/).flatten

    expect(body_refs).to eq(%w[1 2])
    expect(ref_refs).to eq(%w[1 3])
  end

  it "links a mailto macro inside a table cell" do
    adoc = HEADER + <<~ADOC
      == Scope

      |===
      | Email | mailto:someone@example.org[]
      |===
    ADOC
    xml = compile_model(adoc)

    expect(xml).to match(%r{<link target="mailto:someone@example\.org"\s*/>})
    expect(xml).not_to include("mailto:someone@example.org[]")
  end

  it "carries a personal affiliation's abbreviation and address" do
    adoc = <<~ADOC
      = Affiliation details test
      :docnumber: 1
      :fullname: Maurice G. Cox
      :affiliation: National Physical Laboratory
      :affiliation_abbrev: NPL
      :address: Teddington, Middlesex TW11 0LW, UK
      :language: en
      :title-main-en: Affiliation details test
      :doctype: monographie
      :mn-document-class: bipm
      :mn-output-extensions: xml
      :local-cache-only:
    ADOC
    xml = compile_model(adoc)

    expect(xml).to include("<name>National Physical Laboratory</name>")
    expect(xml).to include("<abbreviation>NPL</abbreviation>")
    expect(xml).to include(
      "<formattedAddress>Teddington, Middlesex TW11 0LW, UK</formattedAddress>",
    )
  end

  it "renders an inline stem in a document title" do
    adoc = <<~ADOC
      = The relation between the numbers stem:[ii(M)_r] and stem:[ii(B)_j]
      :docnumber: 1
      :language: en
      :title-main-en: The relation between the numbers stem:[ii(M)_r] and stem:[ii(B)_j]
      :doctype: working-party-note
      :mn-document-class: bipm
      :mn-output-extensions: xml
      :local-cache-only:
    ADOC
    xml = compile_model(adoc)
    title = xml[%r{<title[^>]*type="title-main"[^>]*>.*?</title>}m]

    expect(title).to include("<stem ")
    expect(title).not_to include("stem:[ii(M)_r]")
  end
end
