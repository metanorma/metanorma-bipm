module Metanorma
  module Bipm
    module Presentation
    class Counter < Metanorma::Presentation::XrefGen::Counter
    end

    class Xref < Metanorma::Presentation::Xref
      def parse(docxml)
        @annexlbl =
          if docxml.at(ns("//bibdata/ext/structuredidentifier/appendix"))
            @labels["appendix"]
          else
            @labels["annex"]
          end
        super
      end

      UNNUM = "@unnumbered = 'true'".freeze

      SECTION_ANCESTOR_NAMES = %w[clause annex appendix references terms
                                  definitions foreword introduction
                                  executivesummary acknowledgements].freeze

      # BIPM clauses may carry their name in a quoted variant-title
      # (type="quoted") rather than a title element. Both name the
      # clause for labels and cross-references. Index markers embedded
      # in the title are not part of its text.
      def clause_title(clause, use_elem_name: false)
        t = clause&.at(ns("./title")) ||
          clause&.at(ns("./variant-title[@type = 'quoted']"))
        return super unless t

        c = t.dup
        c.xpath(ns(".//index | .//index-xref")).remove
        c.xpath(ns(".//eref")).each do |e|
          next unless e.text.strip.empty?

          citeas = e["citeas"]
          citeas and e.replace(citeas)
        end
        # The formatted legacy XML indents MathML children, so flattening
        # its text separates each token; the compact model XML carries no
        # indentation, so space the MathML tokens here as well.
        c.xpath(ns(".//stem")).each do |stem|
          text = stem_words(stem).join(" ")
          stem.replace(text_node_xml(text))
        end
        c.text.gsub(/\s+/, " ").strip
      end

      def stem_words(node, words = [])
        node.children.each do |child|
          if child.text?
            stripped = child.text.strip
            words << stripped unless stripped.empty?
          elsif child.element?
            stem_words(child, words)
          end
        end
        words
      end

      # Index markers become bookmarks; label them with the enclosing
      # section rather than the local paragraph/list/table, so an index
      # entry reads "Section 2.3.4" instead of
      # "Section 2.3.4, Paragraph 4" or "Recommendation 1, List 1 2)".
      def bookmark_anchor_names(xml)
        xml.xpath(ns(".//bookmark")).noblank.each do |n|
          id = section_ancestor_id(n)
          if id.nil?
            _parent, id = id_ancestor(n)
          end
          @anchors[n["id"]] = { type: "bookmark", label: nil, value: nil,
                                xref: @anchors.dig(id, :xref) || "???",
                                container: nil }
        end
      end

      def section_ancestor_id(node)
        a = node.ancestors.find do |ancestor|
          SECTION_ANCESTOR_NAMES.include?(ancestor.name) &&
            ancestor["id"] && @anchors.dig(ancestor["id"], :xref)
        end
        a&.[]("id")
      end

      def clause_order_main(_docxml)
        [{ path: "//sections/clause[not(#{UNNUM})] | " \
                 "//sections/terms[not(#{UNNUM})] | " \
                 "//sections/definitions[not(#{UNNUM})] | " \
                 "//sections/references[not(#{UNNUM})]", multi: true },
         { path: "//sections/clause[#{UNNUM}] | " \
                 "//sections/terms[#{UNNUM}] | " \
                 "//sections/definitions[#{UNNUM}] | " \
                 "//sections/references[#{UNNUM}]", multi: true }]
      end

      def main_anchor_names(xml)
        t = clause_order_main(xml)
        n = Counter.new
        t.each_with_index do |a, i|
          xml.xpath(ns(a[:path])).each do |c|
            i.zero? ? section_names(c, n, 1) : unnumbered_section_names(c, 1)
            a[:multi] or break
          end
        end
      end

      NUMBERED_SUBCLAUSES = <<~XPATH.freeze
        ./clause[not(#{UNNUM})] | ./references[not(#{UNNUM})] | ./term[not(#{UNNUM})] | ./terms[not(#{UNNUM})] | ./definitions[not(#{UNNUM})]
      XPATH

      UNNUMBERED_SUBCLAUSES = <<~XPATH.freeze
        ./clause[#{UNNUM}] | ./references[#{UNNUM}] | ./term[#{UNNUM}] | ./terms[#{UNNUM}] | ./definitions[#{UNNUM}]
      XPATH

      def section_name_anchors(clause, num, level)
        xref = labelled_autonum(@labels["clause"], num)
        label = num
        c = clause_title(clause) and title = semx(clause, c, "title")
        @anchors[clause["id"]] =
          { label:, xref:, title:, level:, type: "clause",
            elem: @labels["clause"] }
      end

      def section_names(clause, num, lvl)
        unnumbered_section_name?(clause) and return num
        num.increment(clause)
        lbl = semx(clause, num.print)
        section_name_anchors(clause, lbl, lvl)
        section_subclause_names(clause, lbl, lvl)
        num
      end

      def section_subclause_names(clause, lbl, lvl)
        clause.xpath(ns(NUMBERED_SUBCLAUSES))
          .each_with_object(clause_counter(0)) do |c, i|
            section_names1(c, lbl, i.increment(c).print, lvl + 1)
          end
        clause.xpath(ns(UNNUMBERED_SUBCLAUSES))
          .each { |c| unnumbered_section_names1(c, lvl + 1) }
      end

      def unnumbered_section_names(clause, lvl)
        lbl = clause_title(clause) || "[#{clause['id']}]"
        lbl = semx(clause, lbl, "title")
        @anchors[clause["id"]] = { label: lbl, xref: l10n(%{"#{lbl}"}),
                                   level: lvl, type: "clause" }
        clause.xpath(ns(SUBCLAUSES)).each do |c|
          unnumbered_section_names1(c, lvl + 1)
        end
      end

      def section_name1_anchors(clause, num, level)
        lbl = @labels["subclause"]
        labelled_autonum(@labels[lbl], num)
        num
        @anchors[clause["id"]] =
          { label: num, level: level, xref: labelled_autonum(lbl, num),
            type: "clause", elem: lbl }
      end

      def section_names1(clause, parentnum, num, level)
        lbl = clause_number_semx(parentnum, clause, num)
        @anchors[clause["id"]] = section_name1_anchors(clause, lbl, level)
        section_names1_subclauses(clause, lbl, level)
      end

      def section_names1_subclauses(clause, lbl, level)
        i = Counter.new(0)
        clause.xpath(ns(NUMBERED_SUBCLAUSES)).each do |c|
          section_names1(c, lbl, i.increment(c).print, level + 1)
        end
        clause.xpath(ns(UNNUMBERED_SUBCLAUSES)).each do |c|
          unnumbered_section_names1(c, level + 1)
        end
      end

      def unnumbered_section_names1(clause, level)
        lbl = clause_title(clause) || "[#{clause['id']}]"
        lbl = semx(clause, lbl, "title")
        @anchors[clause["id"]] =
          { label: lbl, xref: %{"#{lbl}"}, level: level, type: "clause" }
        clause.xpath(ns(SUBCLAUSES)).each do |c|
          unnumbered_section_names1(c, level + 1)
        end
      end

      def clause_order_annex(_docxml)
        [{ path: "//annex[not(#{UNNUM})]", multi: true },
         { path: "//annex[#{UNNUM}]", multi: true }]
      end

      def annex_anchor_names(docxml)
        n = Counter.new(0)
        clause_order_annex(docxml).each_with_index do |a, i|
          docxml.xpath(ns(a[:path])).each do |c|
            annex_anchor_names1(c, n, i.zero?)
            a[:multi] or break
          end
        end
      end

      def annex_anchor_names1(clause, counter, numbered)
        if numbered
          counter.increment(clause)
          annex_names(clause, counter.print)
        else unnumbered_annex_names(clause)
        end
      end

      def annex_name_anchors(clause, num)
        { label: annex_name_lbl(clause, num), type: "clause", value: num.to_s,
          xref: labelled_autonum(@annexlbl, num), level: 1, elem: @annexlbl }
      end

      def annex_names(clause, num)
        appendix_names(clause, num)
        @anchors[clause["id"]] = annex_name_anchors(clause, semx(clause, num))
        if @klass.single_term_clause?(clause)
          annex_names1(single_term_child(clause), nil, "A#{num}", 1)
        else
          annex_subclause_names(clause, semx(clause, "A#{num}"))
        end
        hierarchical_asset_names(clause, "A#{num}")
      end

      def single_term_child(clause)
        clause.at(ns("./references | ./terms | ./definitions"))
      end

      def annex_subclause_names(clause, lbl)
        i = Counter.new(0)
        clause.xpath(ns(NUMBERED_SUBCLAUSES)).each do |c|
          annex_names1(c, lbl, i.increment(c).print, 2)
        end
        clause.xpath(ns(UNNUMBERED_SUBCLAUSES))
          .each { |c| unnumbered_annex_names1(c, 2) }
      end

      def unnumbered_annex_anchors(lbl)
        { label: lbl, type: "clause", value: "",
          xref: %{"#{lbl}"}, level: 1 }
      end

      def unnumbered_annex_names(clause)
        lbl = clause_title(clause) || "[#{clause['id']}]"
        lbl = semx(clause, lbl, "title")
        @anchors[clause["id"]] = unnumbered_annex_anchors(lbl)
        unnumbered_annex_subclause_names(clause)
        hierarchical_asset_names(clause, lbl)
      end

      def unnumbered_annex_subclause_names(clause)
        if @klass.single_term_clause?(clause)
          unnumbered_annex_names1(single_term_child(clause), 1)
        else
          clause.xpath(ns(SUBCLAUSES))
            .each { |c| unnumbered_annex_names1(c, 2) }
        end
      end

      def annex_name_anchors1(clause, num, level)
        lbl = @annexlbl
        @anchors[clause["id"]] =
          { label: num, xref: labelled_autonum(lbl, num),
            # l10n("#{lbl}#{num}"),
            level: level, type: "clause", elem: lbl }
      end

      def annex_names1(clause, parentnum, num, level)
        lbl = clause_number_semx(parentnum, clause, num)
        annex_name_anchors1(clause, lbl, level)
        annex_names1_subclauses(clause, lbl, level)
      end

      def annex_names1_subclauses(clause, lbl, level)
        i = Counter.new(0)
        clause.xpath(ns(NUMBERED_SUBCLAUSES)).each do |c|
          annex_names1(c, lbl, i.increment(c).print, level + 1)
        end
        clause.xpath(ns(UNNUMBERED_SUBCLAUSES))
          .each { |c| unnumbered_annex_names1(c, level + 1) }
      end

      def unnumbered_annex_names1(clause, level)
        lbl = clause_title(clause) || "[#{clause['id']}]"
        lbl = semx(clause, lbl, "title")
        @anchors[clause["id"]] = { label: lbl, xref: l10n(%{"#{lbl}"}),
                                   level: level, type: "clause" }
        clause.xpath(ns(SUBCLAUSES))
          .each { |c| unnumbered_annex_names1(c, level + 1) }
      end

      def annex_name_lbl(_clause, num)
        l10n("<strong>#{labelled_autonum(@annexlbl, num)}</strong>")
      end

      def sequential_formula_names(clause, container: false)
        c = Counter.new
        clause.xpath(ns(".//formula")).noblank.each do |t|
          @anchors[t["id"]] = anchor_struct(
            semx(t, c.increment(t).print), t, formula_label(t),
            "formula", { unnumb: t["unnumbered"], container: }
          )
        end
      end

      def formula_label(formula)
        @labels[formula["inequality"] ? "inequality" : "formula"]
      end
    end
  end
end
end
