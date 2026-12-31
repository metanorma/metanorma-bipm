require "metanorma/output"
require "metanorma-generic"
require_relative "presentation/base_convert"

module Metanorma
  module Bipm
    class PdfConvert < Metanorma::Generic::PdfConvert
      def presentation_xml_converter
        Presentation::XMLConvert.new(language: @lang, script: @script)
      end

      def initialize(options)
        super
        @libdir = File.expand_path("../../isodoc/bipm", __dir__)
      end

      def pdf_stylesheet(_docxml)
        doctype = @doctype
        doctype = "brochure" unless %w(guide mise-en-pratique rapport)
          .include? doctype
        "bipm.#{doctype}.xsl"
      end

      def pdf_options(docxml, filename)
        n = configuration.document_namespace
        q = "//m:metanorma/m:bibdata/m:language[@current = 'true']"
        if docxml.root.name == "metanorma-collection" &&
            docxml.at("#{q}[. = 'fr']", "m" => n) &&
            docxml.at("#{q}[. = 'en']", "m" => n)
          return super.tap do |h|
            h["--split-by-language"] = nil
          end
        end
        super
      end

      include Presentation::Init
      include Presentation::BaseConvert
    end
  end
end
