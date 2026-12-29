require "relaton/render"
require "yaml"

module Metanorma
  module Bipm
    #
    # The BIPM flavor's citation renderer: an extension of the
    # relaton-render General facade carrying this gem's CitationStyle
    # instance and its BIPM data elements. Supersedes the 1.x stack
    # this gem carried under lib/metanorma/bipm/relaton_render, which
    # subclassed relaton-render 1.x internals that the 3.0.0.pre
    # engine no longer ships.
    #
    class CitationStyle < ::Relaton::Render::General
      STYLE_PATH = File.join(__dir__, "bipm-style.yml")
      FRENCH_LABELS = YAML.safe_load_file(
        File.join(__dir__, "bipm-style-fr.yml"), freeze: true
      )

      # The BIPM presentation-of-models rules are engine-registered
      # (bipm_*) and selected as pack data in bipm-style.yml. The home
      # resolution stays here: it is the flavor's own
      HOME_PUBLISHERS =
        ["International Organization for Standardization",
         "International Electrotechnical Commission"].freeze

      # 1.x home_standard: ISO/IEC documents by publisher NAME (an
      # abbreviation-only publisher is not home)
      def self.home_publisher?(model)
        Array(model.contributor).any? do |c|
          publisher?(c) && home_organization?(c)
        end
      end

      def self.publisher?(contributor)
        Array(contributor.role).any? do |r|
          (r.is_a?(String) ? r : r.type) == "publisher"
        end
      end

      def self.home_organization?(contributor)
        Array(contributor.organization&.name)
          .any? { |n| HOME_PUBLISHERS.include?(n.content) }
      end

      # The BIPM renderer: the engine's with the home-docid test by
      # publisher name
      class Renderer < ::Relaton::Render::Iso690::Renderer
        # Relaton applies the style's English labels after the language
        # pack. Localize each renderer using the cited item's language.
        def initialize(**options)
          super
          i18n.labels.merge!(FRENCH_LABELS) if i18n.lang == "fr"
        end

        def home_docid?(model)
          CitationStyle.home_publisher?(model)
        end
      end

      class Status < ::Relaton::Render::Iso690::Elements::Status
        private

        def stage
          return super unless @i18n.lang == "fr"

          @i18n.labels.fetch("stage_#{super.downcase}", "")
        end
      end

      # BIPM cites standards as reports. Keep the ISBN alongside the
      # primary designation when a brochure supplies both.
      class Identifier < ::Relaton::Render::Iso690::Elements::Identifier
        # Presentation XML can already include the ISBN label.
        def render_id(id)
          return id.content if id.type == "ISBN" &&
            id.content.match?(/\AISBN[[:space:]]/)

          super
        end

        private

        def cited(candidates)
          return super unless @model.type == "standard"

          super | candidates.select { |id| id.type == "ISBN" }
        end
      end

      private

      # 1.x use_terminator?: home standards carry no bibliography
      # terminator (the entry code ends the cite)
      def terminate_reference(ref, item = nil)
        return ref if item && CitationStyle.home_publisher?(item)

        super
      end

      # The BIPM identifier never surfaces for articles, journals and
      # books (the 1.x authoritative-identifier filter)
      def facade_docids(doc)
        return [] if %w[article journal book].include?(doc["type"])

        super
      end

      def initialize(options = {})
        super
        options = deep_symbolize(options)
        @renderer_opts[:style] = options[:style] || STYLE_PATH
        @renderer_opts[:elements] = { identifier: Identifier, status: Status }
        @renderer = Renderer.new(**@renderer_opts)
      end

      # A collection's items may each declare their own language: the
      # per-language renderer carries the style and home-docid test too
      def renderer_for(lang)
        return @renderer if lang.nil? || lang == @lang

        @renderers_by_lang[lang] ||= Renderer.new(
          **@renderer_opts,
          lang: lang,
          script: %w(ja ko zh).include?(lang) ? nil : "Latn",
        )
      end
    end
  end
end
