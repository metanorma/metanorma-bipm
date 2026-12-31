require "metanorma/presentation"
require "metanorma-generic"
require_relative "init"
require_relative "presentation_doccontrol"
require_relative "presentation_blocks"
require_relative "presentation_biblio"
require_relative "presentation_footnotes"

module Metanorma
  module Bipm
    module Presentation
    class XMLConvert < Metanorma::Generic::PresentationXMLConvert

      def presentation_xml_converter
        self.class.new(language: @lang, script: @script)
      end
      def initialize(options)
        super
        @libdir = File.dirname(__FILE__)
      end

      def update_i18n(i18n)
        if %w(2019).include?(@docscheme)
          %w(level2_ancillary level3_ancillary level2_ancillary_alt
             level3_ancillary_alt).each do |w|
            i18n_conditional_set(i18n, w, "#{w}_2019")
          end
        end
        i18n.set("annex", i18n.get["level2_ancillary"])
        i18n.set("appendix", i18n.get["level3_ancillary"])
      end

      def convert_i18n_init(docxml)
        @docscheme ||= "2021"
        super
        update_i18n(@i18n)
      end

      def i18n_conditional_set(i18n, old, new)
        i18n.get[new] or return
        i18n.set(old, i18n.get[new])
      end

      def annex_delim(_elem)
        ".<tab/>"
      end

      def clause1(elem)
        elem.at("./ancestor::*[@unnumbered = 'true']") and
          elem["unnumbered"] = "true"
        super
      end

      def prefix_name(node, delims, number, elem, fmt_xref_label: true)
        if elem == "title" &&
            n = node.at(ns("./variant-#{elem}[@type = 'quoted']"))
          quoted_title_render(node, elem, n)
        else
          super
        end
      end

      BLACKSQUARE =
        '<span style="font-size:130%">&#x25a0;</span>&#xa0;&#xa0;'.freeze

      def quoted_title_render(node, elem, variant_title)
        add_id(variant_title)
        variant_title.next =
          fmt_caption(BLACKSQUARE, elem, variant_title, {}, {})
        if s = variant_title.next.at(ns("./semx[@element='title']"))
          s["source"] = variant_title["id"]
        end
        # to prevent it rendering, as Semantic XML element
        variant_title.name = "title"
        prefix_name_postprocess(node, elem)
      end

      def conversions(docxml)
        doccontrol docxml
        super
      end

      # Fleet-neutral number-symbol override point (the isodoc/
      # metanorma-iso wave name); the legacy hook name it replaces carried
      # a heritage this stack no longer names.
      def number_formatter_symbols
        { group: "&#xA0;", fraction_group: "&#xA0;",
          fraction_group_digits: 3 }
      end

      def localize_maths(node, locale)
        super
        node.xpath(".//m:mn", MATHML).each do |x|
          x.children = x.text
            .sub(/^(\d)#{@cldr[:g]}(\d) (?= \d\d$ | \d\d#{@cldr[:d]} )/x,
                 "\\1\\2")
            .sub(/(?<= ^\d\d | #{@cldr[:d]}\d\d ) (\d)#{@cldr[:f]}(\d) $/x,
                 "\\1\\2")
        end
      end

      # Feed this flavor's number symbols into isodoc's Plurimath
      # formatter so the flavor defaults keep applying (metanorma/isodoc#949
      # wave). plurimath 0.12 renamed the writer localizer_symbols= to
      # symbols= (plurimath#640/#641), a hard rename: the legacy name is
      # gone on 0.12 and the new name is unknown on 0.11, so the gem floors
      # plurimath at 0.12.
      def mathml1(node, locale)
        @numfmt.symbols = number_formatter_symbols
        @cldr ||= cldr_symbols(locale)
        super
      end

      def cldr_symbols(locale)
        r = number_formatter_symbols
          .transform_values { |v| v.is_a?(String) ? @c.decode(v) : v }
        { g: Regexp.quote(r[:group].to_s),
          f: Regexp.quote(r[:fraction_group].to_s),
          d: Regexp.quote(number_formatter_decimal(locale)) }
      end

      # The locale decimal mark, taken from Plurimath's own locale data by
      # rendering a probe number through the same formatter that renders
      # the MathML numerals.
      def number_formatter_decimal(locale)
        @numfmt.localized_number("0.5", locale: locale)[1]
      end

      # isodoc merges the localiser hook into explicit number-format
      # options; supply this flavor's symbols through the options hash
      # until isodoc renames its read point.
      def explicit_number_formatter_cfg(num, fmt)
        super(num, number_formatter_symbols
          .transform_values do |v|
            v.is_a?(String) ? HTMLEntities.new.decode(v) : v
          end
          .merge(fmt))
      end

      def index1(docxml, indexsect, index)
        dedup_index_xrefs(index, index_bookmark_sections(docxml))
        index.keys.sort.each { |k| index_letter_clause(indexsect, k, index[k]) }
        docxml.xpath(ns("//indexsect//xref")).each { |x| x.children.remove }
        @xrefs.bookmark_anchor_names(docxml)
      end

      # Index locators point at bookmarks; bookmarks within the same
      # section render the same section label, so keep one locator per
      # section for each term.
      def index_bookmark_sections(docxml)
        docxml.xpath(ns("//bookmark[@id]")).each_with_object({}) do |b, m|
          id = @xrefs.section_ancestor_id(b)
          id and m[b["id"]] = id
        end
      end

      def dedup_index_xrefs(node, sections)
        return unless node.is_a?(Hash)

        if node[:xref].is_a?(Array)
          seen = {}
          node[:xref] = node[:xref].select do |xref|
            target = xref[/target=['"]([^'"]+)['"]/, 1]
            key = sections[target] || target || xref
            seen[key] ? false : (seen[key] = true)
          end
        end
        node.each_value { |v| dedup_index_xrefs(v, sections) }
      end

      def index_letter_clause(indexsect, key, entries)
        title = "<title #{add_id_text}>#{key}</title>"
        ul = indexsect.add_child("<clause #{add_id_text}>#{title}<ul></ul>" \
                                 "</clause>").first.at(ns("./ul"))
        words = index_word_buckets(entries)
        # NFD-normalized sort with raw tiebreak, per the collation
        # retirement ordering decision (rhoella/rhoella#24 section 5,
        # metanorma/isodoc#949); the collator monkey patch is gone.
        index_sorted_keys(words.keys).each do |w|
          words[w].each { |w1| ul.add_child(index_entries(w1, entries)) }
        end
      end

      # isodoc inlined index_sort_buckets into index1; rebuild the
      # sortable-key buckets here, grouping words per bucket so each
      # word still renders its own index entry under the letter clause.
      def index_word_buckets(entries)
        entries.keys.each_with_object({}) do |w, v|
          (v[sortable(w).downcase] ||= []) << w
        end
      end

      include Init
    end
  end
end
end
