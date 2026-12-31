require "metanorma/processor"

module Metanorma
  module Bipm
    class Processor < Metanorma::Generic::Processor
      def configuration
        Metanorma::Bipm.configuration
      end

      def output_formats
        super.merge(
          html: "html",
          pdf: "pdf",
        ).tap { |hs| hs.delete(:doc) }
      end

      def version
        "Metanorma::Bipm #{Metanorma::Bipm::VERSION}"
      end

      def output_html_converter(options)
        fonts = { body: options[:bodyfont], header: options[:headerfont],
                  monospace: options[:monospacefont] }.compact
        Metanorma::Core::Isodoc.create(
          :bipm, presxml: false, html_engine: :document,
                 lang: options[:language] || "en",
                 script: options[:script] || "Latn",
                 fonts: fonts.empty? ? nil : fonts
        )
      end

      def output(isodoc_node, inname, outname, format, options = {})
        options_preprocess(options)
        converter = output_converter(format, options)
        return super unless converter

        converter.convert(inname, isodoc_node, nil, outname)
      end

      def output_converter(format, options)
        case format
        when :html then output_html_converter(options)
        when :presentation then Metanorma::Bipm::Presentation::XMLConvert.new(options)
        when :pdf then Metanorma::Bipm::PdfConvert.new(options)
        end
      end
    end
  end
end
