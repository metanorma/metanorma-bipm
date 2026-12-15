require "isodoc"
require "metanorma-generic"
require "metanorma-jcgm"
require_relative "init"
require_relative "presentation_doccontrol"
require_relative "presentation_blocks"
require_relative "presentation_biblio"
require_relative "presentation_footnotes"

module IsoDoc
  module Bipm
    class PresentationXMLConvert < IsoDoc::Generic::PresentationXMLConvert
      def initialize(options)
        super
        @libdir = File.dirname(__FILE__)
      end

      def convert1(docxml, filename, dir)
        @jcgm = docxml.at(ns(<<~XPATH))&.text == "JCGM"
          //bibdata/contributor[role/description = 'committee']/organization/subdivision[@type = 'Committee']/identifier[not(@type = 'full')]
        XPATH
        @xrefs.klass.jcgm = @jcgm
        @jcgm and @jcgm_conv = jcgm_processor(docxml)
        super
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

      def jcgm_processor(docxml)
        jcgm = IsoDoc::Jcgm::PresentationXMLConvert
          .new({ language: @lang, script: @script })
        i18n = jcgm.i18n_init(@lang, @script, @locale, nil)
        jcgm.metadata_init(@lang, @script, @locale, i18n)
        jcgm.info(docxml, nil)
        jcgm
      end

      def eref_localities1(opt)
        @jcgm and return @jcgm_conv.eref_localities1(opt)
        super
      end

      def annex_delim(elem)
        @jcgm and return super
        ".<tab/>"
      end

      def clause(docxml)
        # quotedtitles(docxml)
        super
        @jcgm and
          docxml.xpath(ns("//preface/introduction[clause]")).each do |f|
            clause1(f)
          end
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
        unless @cldr
          r = number_formatter_symbols
            .transform_values { |v| v.is_a?(String) ? @c.decode(v) : v }
          @cldr = {
            g: Regexp.quote(r[:group].to_s),
            f: Regexp.quote(r[:fraction_group].to_s),
            d: Regexp.quote(number_formatter_decimal(locale)),
          }
        end
        super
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
          .transform_values { |v| v.is_a?(String) ? HTMLEntities.new.decode(v) : v }
          .merge(fmt))
      end

      def eref(docxml)
        super
        jcgm_eref(docxml, "//fmt-eref")
      end

      def origin(docxml)
        super
        jcgm_eref(docxml, "//fmt-origin[not(.//termref)]")
      end

      def jcgm_eref(docxml, xpath)
        @jcgm or return
        docxml.xpath(ns(xpath)).each { |x| extract_brackets(x) }
        # merge adjacent text nodes
        docxml.root.replace(Nokogiri::XML(docxml.root.to_xml).root)
        docxml.xpath(ns(xpath)).each do |x| # rubocop: disable Style/CombinableLoops
          if x.parent.next&.text? && /^\],\s+\[$/.match?(x.parent.next.text) &&
              %w(eref origin fmt-eref
                 fmt-origin).include?(x.parent.next.next&.name)
            x.parent.next.replace(", ")
          end
        end
      end

      def extract_brackets(node)
        start = node.at("./text()[1]")
        finish = node.at("./text()[last()]")
        (/^\[/.match?(start&.text) && /\]$/.match?(finish&.text)) or return
        start.replace(start.text[1..-1])
        node.previous = "["
        finish = node.at("./text()[last()]")
        finish.replace(finish.text[0..-2])
        node.next = "]"
      end

      def index1(docxml, indexsect, index)
        index.keys.sort.each do |k|
          c = indexsect
            .add_child "<clause #{add_id_text}><title #{add_id_text}>#{k}</title><ul></ul></clause>"
          # isodoc inlined index_sort_buckets into index1; rebuild the
          # sortable-key buckets here, grouping words per bucket so each
          # word still renders its own index entry under the letter clause.
          words = index[k].keys.each_with_object({}) do |w, v|
            (v[sortable(w).downcase] ||= []) << w
          end
          # NFD-normalized sort with raw tiebreak, per the collation
          # retirement ordering decision (rhoella/rhoella#24 section 5,
          # metanorma/isodoc#949); the collator monkey patch is gone.
          index_sorted_keys(words.keys).each do |w|
            words[w].each do |w1|
              c.first.at(ns("./ul")).add_child(
                index_entries(w1, index[k])
              )
            end
          end
        end
        docxml.xpath(ns("//indexsect//xref")).each { |x| x.children.remove }
        @xrefs.bookmark_anchor_names(docxml)
      end

      include Init
    end
  end
end
