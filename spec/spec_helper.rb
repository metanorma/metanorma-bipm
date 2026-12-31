require "simplecov"
SimpleCov.start do
  add_filter "/spec/"
end

require "bundler/setup"
# The html/pdf comparison specs route canon's pretty-printer through
# moxml; leptris rejects HTML-ish content there (leptris#1564) while
# production never runs canon. The tolerant adapter is for the spec
# environment only.
require "moxml"
Moxml.configure { |c| c.adapter = :nokogiri }
require "metanorma-bipm"
require "metanorma/bipm"
require "rspec/matchers"
require "canon/rspec_matchers"
require "htmlentities"
require "relaton/iso"
require "canon"
require_relative "support/uuid_mock"

Canon::Config.instance.profile = :metanorma

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  config.around do |example|
    Dir.mktmpdir("rspec-") do |dir|
      Dir.chdir(dir) { example.run }
    end
  end
end

OPTIONS = [{ backend: :bipm, header_footer: true }].freeze

DOC_SCHEME_2019 = <<~XML.freeze
  <metanorma-extension><presentation-metadata><document-scheme>2019</document-scheme></presentation-metadata></metanorma-extension>
XML

def presxml_options
  { semanticxmlinsert: "false" }
end

def metadata(hash)
  hash.sort.to_h.delete_if do |k, v|
    k.to_s == "bibdata" || v.nil? || (v.respond_to?(:empty?) && v.empty?)
  end
end

GUID_PATTERN = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-" \
               "[0-9a-f]{4}-[0-9a-f]{12}".freeze
GUID_ID_RE = %r{ id="_#{GUID_PATTERN}+"}
GUID_FN_ID_RE = %r{ id="fn:_#{GUID_PATTERN}+"}
GUID_FN_HREF_RE = %r{ href="#fn:_#{GUID_PATTERN}+"}
GUID_BIBITEMID_RE = %r( bibitemid="_#{GUID_PATTERN}")

def strip_guid(html)
  html
    .gsub(GUID_ID_RE, ' id="_"')
    .gsub(GUID_FN_ID_RE, ' id="fn:_"')
    .gsub(GUID_FN_HREF_RE, ' href="#fn:_"')
    .gsub(%r{ semx-id="[^"]*"}, "")
    .gsub(%r{ original-id="_[^"]+"}, ' original-id="_"')
    .gsub(%r{ target="_[^"]+"}, ' target="_"')
    .gsub(%r{ source="_[^"]+"}, ' source="_"')
    .gsub(%r{<fetched>[^<]+</fetched>}, "<fetched/>")
    .gsub(%r{ schema-version="[^"]+"}, "")
    .gsub(GUID_BIBITEMID_RE, ' bibitemid="_"')
end

def htmlencode(html)
  HTMLEntities.new.encode(html, :hexadecimal)
    .gsub("&#x3e;", ">")
    .gsub("&#xa;", "\n")
    .gsub("&#x22;", '"')
    .gsub("&#x3c;", "<")
    .gsub("&#x26;", "&")
    .gsub("&#x27;", "'")
    .gsub(/\\u(....)/) { "&#x#{$1.downcase};" }
end

ASCIIDOC_BLANK_HDR = <<~HDR.freeze
  = Document title
  Author
  :docfile: test.adoc
  :nodoc:
  :novalid:

HDR

LOCAL_CACHED_ISOBIB_BLANK_HDR = <<~HDR.freeze
  = Document title
  Author
  :docfile: test.adoc
  :nodoc:
  :novalid:
  :local-cache-only: spec/relatondb

HDR

VALIDATING_BLANK_HDR = <<~HDR.freeze
  = Document title
  Author
  :docfile: test.adoc
  :nodoc:

HDR

def boilerplate_read(file)
  conv = Metanorma::Bipm::Converter.new(:bipm, {})
  cl = Metanorma::Bipm::Cleanup.new(conv)
  HTMLEntities.new.decode(
    cl.boilerplate_file_restructure(file)
    .to_xml.gsub(/<(\/)?sections>/, "<\\1boilerplate>")
      .gsub(/ id="_[^"]+"/, " id='_'"),
  )
end

def boilerplate(lang)
  boilerplate_read(
    File.read(boilerplate_filepath(lang), encoding: "utf-8")
    .gsub("{{ agency }}", "BIPM")
    .gsub("{{ docyear }}", Date.today.year.to_s)
    .gsub(/\{% if unpublished %\}.*\{% endif %\}/m, "")
    .gsub(/(?<=\p{Alnum})'(?=\p{Alpha})/, "’")
    .gsub("<p ", "<p id='_' ")
    .gsub("<p>", "<p id='_'>")
    .gsub("<quote ", "<quote id='_' ")
    .gsub("<quote>", "<quote id='_'>"),
  ).gsub(/’/, "&#8217;").gsub(/©/, "&#169;")
end

def boilerplate_filepath(lang)
  file = case lang
         when "en", "fr"
           "boilerplate-#{lang}.adoc"
         end

  File.join(File.dirname(__FILE__), "..", "lib", "metanorma", "bipm", file)
end

BIPM_LOGO = <<~XML.freeze
  <logo type="full">
     <image src="" mimetype="image/svg+xml">
     #{File.read('./lib/metanorma/bipm/assets/logo/bipm-logo_full.svg').sub(
       '<?xml version="1.0" encoding="UTF-8"?>', ''
     ).sub('<svg ', '<svg preserveaspectratio="xMidYMin slice" ')}
     </image>
  </logo>
  <logo type="small">
     <image src="" mimetype="image/svg+xml">
     #{File.read('./lib/metanorma/bipm/assets/logo/bipm-logo_bipm.svg').sub(
       '<?xml version="1.0" encoding="UTF-8"?>', ''
     ).sub('<svg ', '<svg preserveaspectratio="xMidYMin slice" ')}
     </image>
  </logo>
XML

BLANK_HDR = <<~HDR.freeze
    <metanorma xmlns="https://www.metanorma.org/ns/standoc" version="#{Metanorma::Bipm::VERSION}" type="semantic" flavor="bipm">
    <bibdata type="standard">
      <docidentifier primary="true" type="BIPM">BIPM </docidentifier>
      <contributor>
        <role type="author"/>
        <organization>
          <name>#{Metanorma::Bipm.configuration.organization_name_long['en']}</name>
          <abbreviation>#{Metanorma::Bipm.configuration.organization_name_short}</abbreviation>
        </organization>
      </contributor>
      <contributor>
        <role type="publisher"/>
        <organization>
          <name>#{Metanorma::Bipm.configuration.organization_name_long['en']}</name>
          <abbreviation>#{Metanorma::Bipm.configuration.organization_name_short}</abbreviation>
        </organization>
      </contributor>
      <language>en</language>
      <script>Latn</script>
      <status>
        <stage>in-force</stage>
      </status>
      <copyright>
        <from>#{Time.now.year}</from>
        <owner>
          <organization>
            <name>#{Metanorma::Bipm.configuration.organization_name_long['en']}</name>
            <abbreviation>#{Metanorma::Bipm.configuration.organization_name_short}</abbreviation>
          </organization>
        </owner>
      </copyright>
      <ext>
        <doctype>brochure</doctype>
        <flavor>bipm</flavor>
      </ext>
    </bibdata>
    <metanorma-extension>
          <semantic-metadata>
         <stage-published>true</stage-published>
      </semantic-metadata>
     <presentation-metadata>
        <toc-heading-levels>2</toc-heading-levels>
        <html-toc-heading-levels>2</html-toc-heading-levels>
        <doc-toc-heading-levels>2</doc-toc-heading-levels>
        <pdf-toc-heading-levels>2</pdf-toc-heading-levels>
            </presentation-metadata>
          </metanorma-extension>
  #{boilerplate('en')}
HDR

HTML_HDR = <<~HDR.freeze
  <body lang="EN-US" link="blue" vlink="#954F72" xml:lang="EN-US" class="container">
    <div class="title-section">
      <p>&#160;</p>
    </div>
    <br/>
    <div class="prefatory-section">
      <p>&#160;</p>
    </div>
    <br/>
    <div class="main-section">
HDR

def mock_pdf
  allow(Mn2pdf).to receive(:convert) do |url, output,|
    FileUtils.cp(url.delete('"'), output.delete('"'))
  end
end
