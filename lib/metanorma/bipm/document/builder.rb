# frozen_string_literal: true

require "metanorma/standoc"
require "relaton/bipm"
require "strscan"

module Metanorma
  module Bipm
    module Document
      # The BIPM document builder: the Standoc section structure with the
      # BIPM preface, clause, annex and bibliography partition, and the BIPM
      # bibliographic record as a Relaton BIPM item.
      class Builder < ::Metanorma::Document::Builder
        S = ::Metanorma::Standoc::Document::Sections

        autoload :Bibdata, "#{__dir__}/builder/bibdata"

        def build_body(root, body)
          root.preface ||= S::Preface.new
          root.preface.content ||= []
          root.sections ||= S::Sections.new
          root.sections.clause ||= []
          root.annex ||= []
          root.bibliography ||= S::BibliographySection.new
          root.bibliography.references ||= []

          body.each_with_index do |node, index|
            next if comment?(node)

            at = "document/#{index}"
            case node
            when CORE::Bibliography
              add_bibliography(root, node, at)
            when CORE::SectionElement
              add_section(root, node, at)
            when CORE::HeaderElement
              add_section(root, node, at) unless node.document_title?
            when CORE::FrontmatterBlock
              next
            else
              add_loose_block(root, node, at)
            end
          end
          root
        end

        # The publication state: a stage listed in the flavor's published
        # stages (`in-force`, `retired`) is published even though its code is
        # not numeric.
        def extension_stage_published(root)
          declared = @node&.attr("docstage-published")
          unless declared.nil?
            return declared == "true" ? "true" : "false"
          end

          stage = root.bibdata&.status&.stage&.content.to_s
          published = stage.casecmp("published").zero? ||
            published_stages.include?(stage) ||
            (!stage.empty? && stage.to_i.positive? && stage.to_i >= 60)
          published ? "true" : "false"
        end

        # The BIPM semantic XML carries no TOC heading levels in the
        # presentation metadata.
        def toc_levels
          { toc: nil, html: nil, doc: nil, pdf: nil }
        end

        private

        def published_stages
          Array(Metanorma::Bipm.configuration.published_stages)
            .map(&:to_s)
        end

        def add_section(root, node, path)
          case section_style(node)
          when "preface"
            append(root.preface, "clause", preface_section(node, path))
          when "appendix"
            append(root, "annex", annex_section(node, path))
          when "bibliography"
            add_bibliography_section(root, node, path)
          else
            append(root.sections, "clause", clause_section(node, path))
          end
        end

        # A section attribute: an element attribute, or the section's
        # block-header attribute list (`style`, `role`, `obligation`).
        def attribute_value(node, name)
          value = node.attr(name.to_s)
          return value.to_s unless value.nil?
          return unless node.is_a?(CORE::SectionElement)

          entry = Array(node.attributes&.entries).find do |item|
            item.key.to_s == name.to_s
          end
          entry&.value&.to_s
        end

        # A section whose block-header attribute list declares its role:
        # `[.preface]` (the role shorthand), `[appendix]`, `[bibliography]`.
        def section_style(node)
          value = attribute_value(node, "style").to_s
          value = attribute_value(node, "role").to_s if value.empty?
          value.sub(/\A\./, "")
        end

        def preface_section(node, path)
          section = S::ContentSection.new
          section_identity(section, node, obligation: "informative")
          section.title = section_title(node)
          add_section_children(section, node, path, :preface)
          section
        end

        def clause_section(node, path)
          section = S::ClauseSection.new
          section.clause = []
          section_identity(section, node, obligation: "normative")
          section.title = section_title(node)
          add_section_children(section, node, path, :clause)
          section
        end

        def annex_section(node, path)
          section = S::AnnexSection.new
          section_identity(section, node, obligation: "normative")
          section.title = section_title(node)
          add_section_children(section, node, path, :annex)
          section
        end

        def section_identity(section, node, obligation:)
          section.id = "_#{Metanorma::Utils.random_uuid}"
          anchor = authored_anchor(node)
          section.anchor = anchor if anchor
          section.obligation = obligation
          type = attribute_value(node, "type")
          if type && !type.empty? && section.class.attributes.key?(:type)
            section.type = type
          end
          section
        end

        def section_title(node)
          title = node.title.to_s
          title = attribute_value(node, "title").to_s if title.empty?
          value = substitute_attributes(title)
          return nil if value.strip.empty?

          element = C::Inline::TitleWithAnnotationElement.new(
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          inline_markup_text(element, value, new_markup_state, "title")
          element
        end

        def add_section_children(parent, node, path, kind)
          Array(node.children).each_with_index do |child, index|
            next if comment?(child)

            at = "#{path}/children/#{index}"
            if child.is_a?(CORE::SectionElement) ||
               (child.is_a?(CORE::HeaderElement) && !child.document_title?)
              append(parent, "clause", subsection(child, at, kind))
            elsif child.is_a?(CORE::Bibliography)
              add_bibliography(@root, child, at)
            else
              block(parent, child, at)
            end
          end
        end

        def subsection(node, path, kind)
          case kind
          when :preface then preface_section(node, path)
          when :annex then annex_section(node, path)
          else clause_section(node, path)
          end
        end

        def add_loose_block(root, node, path)
          section = S::ClauseSection.new(id: "_#{Metanorma::Utils.random_uuid}")
          section.obligation = "normative"
          block(section, node, path)
          append(root.sections, "clause", section)
        end

        # The bibliography section: the references resolved to Relaton
        # records through the document's reference database (the source's
        # local relaton cache), the authored citation key carried as the
        # entry's anchor.
        def add_bibliography(root, node, path)
          section = S::StandardReferencesSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            normative: false,
            obligation: "informative",
          )
          section.title = section_title(node)
          section.references = Array(node.entries).each_with_index.map do |entry, index|
            track_refid(entry.anchor_name)
            resolve_bibliography_entry(entry, "#{path}/#{index}")
          end
          append(root.bibliography, "references", section)
        end

        def resolve_bibliography_entry(entry, path)
          unsupported(entry, path, "bibliographic URL") if entry.url
          item = bibliography_resolver.resolve(entry)
          smartformat_bibliography_item(item)
          bibitems[entry.anchor_name.to_s] = item
          item
        end

        def bibliography_resolver
          @bibliography_resolver ||=
            ::Metanorma::Document::Builder::Bibliography.new(@converter,
                                                             @node)
        end

        def smartformat_bibliography_item(item)
          Array(item.title).each { |title| smartformat_field(title) }
          Array(item.abstract).each { |abstract| smartformat_field(abstract) }
          Array(item.relation).each do |relation|
            smartformat_bibliography_item(relation.bibitem) if relation.bibitem
          end
          item
        end

        def smartformat_field(field)
          content = field.content
          return unless content.is_a?(String)

          formatted = Metanorma::Utils.smartformat(content)
          field.content = formatted unless formatted == content
        end

        def bibitems
          @bibitems ||= {}
        end

        # A `[bibliography]` section carrying its entries as a list: the
        # Ceradoc AsciiDoc front end normally yields a Bibliography block;
        # this path covers a section-shaped bibliography.
        def add_bibliography_section(root, node, path)
          section = S::StandardReferencesSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            normative: false,
            obligation: "informative",
          )
          section.title = section_title(node)
          section.references = []
          Array(node.children).each_with_index do |child, index|
            next unless child.respond_to?(:items)

            Array(child.items).each_with_index do |item, i|
              text = item.to_s
              entry = CORE::BibliographyEntry.new(
                anchor_name: nil,
                document_id: nil,
                ref_text: text,
              )
              item_model = ::Relaton::Bib::ItemData.new(
                id: "_#{Metanorma::Utils.random_uuid}",
                type: "standard",
                formattedref: ::Relaton::Bib::Formattedref.new(
                  format: "application/x-isodoc+xml",
                  content: text,
                ),
              )
              section.references << item_model
            end
          end
          append(root.bibliography, "references", section)
        end

        # The BIPM document's bibliographic record: the Relaton BIPM item
        # built from the document attributes.
        def bibliography_data(_document)
          Bibdata.build(@node, converter: @converter)
        end

        # Table cell styles the Ceradoc model carries: `asciidoc` cells hold
        # block content (paragraphs, figures); the other styles are the
        # source's presentation hints, which the semantic XML does not keep.
        ASCII_DOC_CELL_STYLES = %w(asciidoc a).freeze

        def table(node, path)
          authored = node.id && !node.id.to_s.empty?
          result = C::Tables::TableBlock.new(
            id: authored ? "_#{Metanorma::Utils.random_uuid}" : id(node, path),
            width: node.width,
          )
          result.anchor = node.id if authored
          name = title_text(node.title) if node.title
          if name.nil? || name.empty?
            result.unnumbered = true
          else
            result.name = C::Inline::NameWithIdElement.new(
              id: "_#{Metanorma::Utils.random_uuid}", text: name,
            )
          end
          unsupported(node, path, "table grid") if node.grid
          unless Array(node.cols).empty?
            result.colgroup = C::Tables::ColGroupElement.new(col: node.cols.map do |width|
              C::Tables::ColElement.new(width: width)
            end)
          end
          body = C::Tables::TableBodySection.new
          with_footnote_scope(Object.new) do
            Array(node.rows).each_with_index do |row, i|
              tr = C::Tables::TextTableRow.new(id: row.id)
              Array(row.cells).each_with_index do |cell, j|
                append_table_cell(tr, row, cell, "#{path}/#{i}/#{j}")
              end
              append(body, "tr", tr)
            end
          end
          result.tbody = body
          result
        end

        # The typographic substitutions the legacy text cleanup applies to
        # every text node; the source's `&nbsp;` entity is a plain space in
        # the semantic XML.
        def smart_text(text)
          super(text.to_s.gsub("&nbsp;", " "))
        end

        # The BIPM source writes its TOC tabs as `pass:[<tab/>]` raw inline
        # passthroughs. The known tab and break markup become their inline
        # models; any other raw markup is kept as text.
        def inline(parent, node, path)
          if node.is_a?(CORE::RawInlineElement)
            raw_inline(parent, node, path)
          else
            super
          end
        end

        def raw_inline(parent, node, path)
          content = node.content.to_s.strip
          case content
          when "<tab/>", "<tab />"
            append(parent, "tab", C::Inline::TabElement.new)
          when "<br/>", "<br />"
            append(parent, "br", C::Inline::BrElement.new)
          else
            append(parent, "#text", content)
          end
        end

        # The Metanorma source markup the AsciiDoc CoreModel leaves as text:
        # index terms (`(((term)))`), index ranges
        # (`index-range:anchor[(((term)))]`), bookmarks (`[[anchor]]`), and
        # the inline stem macro in titles. The markup becomes the document
        # model's inline elements; the text around it stays text.
        MARKUP_TOKEN = /\(\(\(|index-range:[A-Za-z0-9_.:-]+\[|index:see\[[^\]]*\]|\[\[[^\[\]]+\]\]|stem:\[(?:[^\[\]]|\[[^\[\]]*\])*\]|\]/m

        def inline_content(target, node, path, children: nil)
          if node.is_a?(CORE::TextContent)
            inline_markup_text(target, node.text.to_s, new_markup_state, path)
            return
          end

          if children.nil? && node.is_a?(CORE::InlineElement) &&
             !Array(node.nested_elements).empty?
            unless Array(node.children).empty?
              unsupported(node, path, "ambiguous children and nested_elements")
            end
            children = Array(node.nested_elements)
          end
          children ||= Array(node.children)
          if children.empty?
            text = node.content
            text ||= Array(node.lines).join("\n") if node.is_a?(CORE::Block) &&
              !Array(node.lines).empty?
            inline_markup_text(target, text.to_s, new_markup_state, path) unless text.nil?
          else
            state = new_markup_state
            children.each_with_index do |child, index|
              at = "#{path}/#{index}"
              if child.is_a?(CORE::TextContent)
                inline_markup_text(target, child.text.to_s, state, at)
              elsif state[:mode] == :index
                state[:buffer] << capture_inline_text(child)
              else
                inline(target, child, at)
              end
            end
            flush_markup_state(target, state, path)
          end
        end

        def new_markup_state
          { mode: :normal, depth: 0, buffer: +"", range: 0 }
        end

        def append_markup_text(target, text)
          append(target, "#text", smart_text(text)) unless text.empty?
        end

        def inline_markup_text(target, text, state, path)
          scanner = StringScanner.new(text.to_s)
          until scanner.eos?
            if state[:mode] == :index
              ch = scanner.getch
              if ch == "("
                state[:depth] += 1
                state[:buffer] << ch
              elsif ch == ")"
                if state[:depth].positive?
                  state[:depth] -= 1
                  state[:buffer] << ch
                elsif scanner.peek(2) == "))"
                  scanner.pos += 2
                  close_index(target, state)
                else
                  state[:buffer] << ch
                end
              else
                state[:buffer] << ch
              end
              next
            end

            chunk = scanner.scan_until(MARKUP_TOKEN)
            if chunk.nil?
              append_markup_text(target, scanner.rest)
              scanner.terminate
            else
              token = scanner.matched
              before = chunk[0, chunk.length - token.length]
              append_markup_text(target, before) unless before.empty?
              handle_markup_token(target, token, state, path)
            end
          end
        end

        def handle_markup_token(target, token, state, path)
          case token
          when "((("
            state[:mode] = :index
            state[:depth] = 0
            state[:buffer] = +""
          when "]"
            if state[:range].positive?
              state[:range] -= 1
            else
              append_markup_text(target, "]")
            end
          when /\Aindex-range:[A-Za-z0-9_.:-]+\[\z/
            state[:range] += 1
          when /\Aindex:see\[/
            # not modelled in the document inline vocabulary
          when /\A\[\[(.+)\]\]\z/
            emit_bookmark(target, Regexp.last_match(1), path)
          when /\Astem:\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\z/m
            emit_stem(target, Regexp.last_match(1), path)
          end
        end

        def emit_bookmark(target, anchor, _path)
          bookmark = C::IdElements::Bookmark.new(
            anchor: anchor,
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          append(target, "bookmark", bookmark)
        end

        def emit_stem(target, content, path)
          stem = CORE::StemElement.new(
            content: content, stem_type: "asciimath",
          )
          inline(target, stem, path)
        end

        def close_index(target, state)
          raw = state[:buffer].to_s
          state[:mode] = :normal
          state[:depth] = 0
          state[:buffer] = +""
          primary, secondary = split_index_term(raw)
          primary = clean_index_term(primary)
          secondary = clean_index_term(secondary) if secondary
          return if primary.empty?

          index = C::EmptyElements::IndexElement.new(primary: primary)
          index.secondary = secondary if secondary && !secondary.empty?
          append(target, "index", index)
        end

        # An index term's primary and secondary are separated by a top-level
        # comma (a comma inside parentheses or quotes is part of the term).
        def split_index_term(text)
          depth = 0
          quote = nil
          text.each_char.with_index do |ch, index|
            if quote
              if (quote == "“" && ch == "”") ||
                 (quote == '"' && ch == '"')
                quote = nil
              end
            elsif ch == "“" || ch == '"'
              quote = ch
            elsif "([{".include?(ch)
              depth += 1
            elsif ")]}".include?(ch)
              depth -= 1 if depth.positive?
            elsif ch == "," && depth.zero?
              return [text[0...index], text[(index + 1)..].to_s]
            end
          end
          [text, nil]
        end

        def clean_index_term(text)
          smart_text(text.to_s).gsub(/[“”"]/, "").strip
        end

        def capture_inline_text(node)
          case node
          when CORE::TextContent then node.text.to_s
          when CORE::InlineElement
            content = node.content
            return content.to_s unless content.nil?

            Array(node.children).map { |child| capture_inline_text(child) }.join
          else
            ""
          end
        end

        def flush_markup_state(target, state, _path)
          return unless state[:mode] == :index

          append_markup_text(target, "(((" + state[:buffer].to_s)
          state[:mode] = :normal
          state[:buffer] = +""
        end

        # The BIPM source writes its display formulae as `[stem%unnumbered]`
        # pass blocks; the Ceradoc AsciiDoc front end reads the `%` option
        # form as a raw pass block rather than a stem block. The block is a
        # formula: the AsciiMath source in the block's own stem vocabulary.
        def block(parent, node, path)
          if node.is_a?(CORE::PassBlock)
            pass_formula_block(parent, node, path)
          elsif node.is_a?(CORE::ParagraphBlock) && node.title
            # a paragraph's block caption (`.Foreword`) is not semantic content
            append(parent, "p", paragraph(node, path))
          else
            super
          end
        end

        def pass_formula_block(parent, node, path)
          stem = CORE::StemBlock.new(
            id: node.id,
            content: node.content.to_s,
            lines: Array(node.lines),
            language: "asciimath",
          )
          formula = C::AncillaryBlocks::FormulaBlock.new(
            id: id(node, path),
            unnumbered: true,
            stem: stem_element(stem, "true", path),
          )
          append(parent, "formula", formula)
        end

        def append_table_cell(tr, row, cell, path)
          style = cell.style.to_s
          header = cell.header || row.header || style == "header"
          klass = header ? C::Tables::HeaderTableCell : C::Tables::TextTableCell
          td = klass.new(id: cell.id, colspan: cell.colspan,
                         rowspan: cell.rowspan,
                         align: cell.alignment || "left",
                         valign: cell.vertical_alignment || "top")
          if ASCII_DOC_CELL_STYLES.include?(style)
            asciidoc_cell(td, cell, path)
          else
            inline_content(td, cell, path)
          end
          append(tr, header ? "th" : "td", td)
        end

        # An AsciiDoc cell holds block content; the Ceradoc AsciiDoc front end
        # keeps only the cell's text, so the cell's source is parsed through
        # the document model's own source front end.
        def asciidoc_cell(td, cell, path)
          source = cell.content.to_s
          if source.strip.empty?
            append(td, "p", paragraph(cell, "#{path}/p"))
            return
          end

          core = ::Metanorma::Document::Builder::Source.parse(
            source, format: :asciidoc,
                    base_dir: @node&.attr("docdir"), resolve_includes: false,
          )
          Array(core.children).each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(CORE::ParagraphBlock)
              append(td, "p", paragraph(child, at))
            else
              block(td, child, at)
            end
          end
        end
      end
    end
  end
end
