module Metanorma
  module Bipm
    module Presentation
    class XMLConvert < Metanorma::Generic::PresentationXMLConvert
      def fn_label_brackets(fnote)
        "<sup><span class='fmt-label-delim'>(</span>" \
          "#{fn_label(fnote)}" \
          "<span class='fmt-label-delim'>)</span></sup>"
      end

      def fn_ref_label(fnote)
        fn_label_brackets(fnote)
      end

      def fn_body_label(fnote)
        fn_label_brackets(fnote)
      end

      # explode out all the subclauses into separate entries
      # assume no hanging clauses
      def sort_footnote_sections(docxml)
        ret = super
        ret.flat_map do |x|
          explode_subclauses(x)
        end
      end

      def explode_subclauses(clause)
        clause.at(ns(".//clause")) or return [clause]
        (clause.xpath(ns(".//clause")) - clause.xpath(ns(".//clause//clause")))
          .map { |x| explode_subclauses(x) }
          .flatten.unshift(clause)
      end

      # quote/table/fn references are not unique within quote
      # if there are multiple tables
      def renumber_document_footnote_key(fnote)
        key = fnote["reference"]
        (t = fnote.at("./ancestor::xmlns:table")) and
          key = "#{t['id']} #{key}"
        key
      end

      def renumber_document_footnote(fnote, idx, seen)
        fnote["original-reference"] = fnote["reference"]
        key = renumber_document_footnote_key(fnote)
        if seen[key]
          fnote["reference"] = seen[key]
        else
          seen[key] = idx
          fnote["reference"] = idx
          idx += 1
        end
        idx
      end

      def document_footnotes(docxml)
        sects = sort_footnote_sections(docxml)
        excl = non_document_footnotes(docxml)
        fns = filter_document_footnotes(sects, excl)
        sects.each_with_index do |s, i|
          ret = footnote_collect(renumber_document_footnotes(fns[i], 1))
          f = footnote_container(fns[i], ret) and s << f
        end
      end

      def filter_document_footnotes(sects, excl)
        sects.each_with_object([]) do |s, m|
          docfns = s.xpath(ns(".//fn")) - excl - s.xpath(ns(".//clause//fn"))
          m << docfns
        end
      end

      def renumber_document_footnotes(fns, idx)
        fns.each_with_object({}) do |f, seen|
          idx = renumber_document_footnote(f, idx, seen)
        end
        fns
      end

      def table_fn(elem)
        !elem.ancestors("quote").empty? and return
        super
      end

      def table_footnotes(docxml)
        table_fns = docxml.xpath(ns("//table//fn")) -
          docxml.xpath(ns("//table/name//fn")) -
          docxml.xpath(ns("//table/fmt-name//fn"))
        table_fns -= docxml.xpath(ns("//quote//table//fn"))
        table_fns
      end
    end
  end
end
end
