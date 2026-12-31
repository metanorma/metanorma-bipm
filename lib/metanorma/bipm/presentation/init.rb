require "metanorma/presentation"
require_relative "metadata"
require_relative "xref"
require_relative "../i18n"

module Metanorma
  module Bipm
    module Presentation
    module Init
      def metadata_init(lang, script, locale, labels)
        @meta = Metadata.new(lang, script, locale, labels)
      end

      def xref_init(lang, script, _klass, labels, options)
        html = XrefHost.new(language: lang, script: script)
        @xrefs = Xref.new(lang, script, html, labels, options)
      end

      def i18n_init(lang, script, locale, i18nyaml = nil)
        i18ns = [i18nyaml, Metanorma::Bipm.configuration.i18nyaml[lang],
                 @i18nyaml]
        @i18n = I18n.new(lang, script, locale: locale,
                                       i18nyaml: i18ns)
      end

      def bibrenderer(options = {})
        require_relative "../citation_style"

        Metanorma::Bipm::CitationStyle.new(options
          .merge(language: @lang, script: @script, i18nhash: @i18n.get))
      end

      def amd?(_text)
        false
      end
    end
  end
end
end
