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
          root.sections ||= S::Sections.new
          root.sections.clause ||= []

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

        # Greek letters and uppercase Latin single-letter identifiers are
        # upright in the BIPM typography; lowercase Latin stays italic.
        def mathml_mi_italics
          { uppergreek: false, upperroman: false,
            lowergreek: false, lowerroman: true }
        end

        private

        def published_stages
          Array(Metanorma::Bipm.configuration.published_stages)
            .map(&:to_s)
        end

        def add_section(root, node, path)
          case section_style(node)
          when "preface"
            root.preface ||= S::Preface.new
            root.preface.content ||= []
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
          if section.class.attributes.key?(:unnumbered) && unnumbered_section?(node)
            section.unnumbered = true
          end
          section
        end

        def unnumbered_section?(node)
          style = attribute_value(node, "style").to_s
          style.include?("%unnumbered") || style.split(",").include?("unnumbered") ||
            attribute_value(node, "unnumbered") == "true"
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
            elsif toc_section?(parent) && child.is_a?(CORE::ListBlock)
              wrap_toc_list(parent, child, at)
            else
              block(parent, child, at)
            end
          end
        end

        def toc_section?(section)
          section.is_a?(S::ClauseSection) && section.type.to_s == "toc"
        end

        # A `[type=toc]` section's list is a table of contents: the legacy
        # cleanup wraps the section's top-level list in a <toc> element.
        def wrap_toc_list(parent, node, path)
          scratch = S::ClauseSection.new(id: "_#{Metanorma::Utils.random_uuid}")
          list_block(scratch, node, path)
          list = Array(scratch.unordered_lists).last
          toc = Metanorma::Standoc::Document::Blocks::ToC.new(list: list)
          append(parent, "toc", toc)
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
          root.bibliography ||= S::BibliographySection.new
          root.bibliography.references ||= []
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
        # index terms (`((term))` and `(((term)))`), index ranges
        # (`index-range:anchor[(((term)))]`), index cross-references
        # (`index:see[primary,target]`), bookmarks (`[[anchor]]`), and the
        # inline stem macro in titles. The markup becomes the document
        # model's inline elements; the text around it stays text.
        MARKUP_TOKEN = /\(\(\(|\(\(|index-range:[A-Za-z0-9_.:-]+\[|index:see\[[^\]]*\]|\[\[[^\[\]]+\]\]|stem:\[(?:[^\[\]]|\[[^\[\]]*\])*\]|\]/m
        STEM_TOKEN = /stem:\[(?:[^\[\]]|\[[^\[\]]*\])*\]/m
        INDEX_CLOSERS = { triple: ["))", 2], double: [")", 1] }.freeze

        def inline_content(target, node, path, children: nil)
          if node.is_a?(CORE::TextContent)
            inline_markup_text(target, node.text.to_s, new_markup_state,
                               path)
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
                index_child(state, child, at)
              else
                inline(target, child, at)
                if child.is_a?(CORE::HardLineBreakElement) &&
                   children[index + 1].is_a?(CORE::TextContent)
                  append(target, "#text", " ")
                end
              end
            end
            flush_markup_state(target, state, path)
          end
        end

        def new_markup_state
          { mode: :normal, depth: 0, quote: nil, buffer: +"", opener: nil,
            closer: nil, levels: [], started: [], range_targets: [] }
        end

        def append_markup_text(target, text)
          append(target, "#text", smart_text(text)) unless text.empty?
        end

        def inline_markup_text(target, text, state, path)
          scanner = StringScanner.new(text.to_s)
          until scanner.eos?
            if state[:mode] == :index
              scan_index_text(target, scanner, state, path)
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

        # Inside an index term: the term text is collected per comma
        # level (primary, secondary, tertiary), with nested inline markup
        # (a stem) becoming children of the term's level element.
        def scan_index_text(target, scanner, state, path)
          if scanner.check(STEM_TOKEN)
            token = scanner.scan(STEM_TOKEN)
            flush_term_text(state)
            content = token[/\Astem:\[(.*)\]\z/m, 1]
            emit_stem(index_term_container(state), content, path)
            state[:started][state[:level]] = true
            return
          end

          ch = scanner.getch
          if ch == "("
            state[:depth] += 1
            state[:buffer] << ch
          elsif ch == ")"
            if state[:depth].positive?
              state[:depth] -= 1
              state[:buffer] << ch
            elsif (closer = INDEX_CLOSERS[state[:closer]]) &&
                  scanner.peek(closer[1]) == closer[0]
              scanner.pos += closer[1]
              close_index(target, state, path)
            else
              state[:buffer] << ch
            end
          elsif ch == "," && state[:depth].zero? && state[:quote].nil? &&
                state[:level] < 2
            flush_term_text(state, final: true)
            state[:level] += 1
            state[:levels][state[:level]] ||= C::EmptyElements::IndexTermText.new
          else
            track_term_quote(state, ch)
            state[:buffer] << ch
          end
        end

        def track_term_quote(state, ch)
          if state[:quote]
            if (state[:quote] == "“" && ch == "”") ||
               (state[:quote] == '"' && ch == '"')
              state[:quote] = nil
            end
          elsif ch == "“" || ch == '"'
            state[:quote] = ch
          end
        end

        # Flush the buffered term text into the current level element: the
        # quotes the source wraps a term in are removed and the level's
        # outer whitespace trimmed (the legacy term cleanup).
        def flush_term_text(state, final: false)
          raw = state[:buffer]
          state[:buffer] = +""
          text = raw.gsub(/[“”"]/, "")
          level = state[:level]
          text = text.lstrip unless state[:started][level]
          text = text.rstrip if final
          return if text.empty?

          state[:started][level] = true
          append_term_text(index_term_container(state), text)
        end

        def append_term_text(container, text)
          append(container, "#text", smart_text(text))
        end

        def index_term_container(state)
          level = state[:level]
          state[:levels][level] ||= C::EmptyElements::IndexTermText.new
        end

        # A nested inline element inside an index term (formatted text, a
        # stem the source front end already parsed): attach it to the
        # term's current level.
        def index_child(state, child, path)
          flush_term_text(state)
          container = index_term_container(state)
          inline(container, child, path)
          state[:started][state[:level]] = true
        end

        def handle_markup_token(target, token, state, path)
          case token
          when "((("
            start_index(state, :triple, token)
          when "(("
            start_index(state, :double, token)
          when "]"
            if state[:range_targets].empty?
              append_markup_text(target, "]")
            else
              state[:range_targets].pop
            end
          when /\Aindex-range:([A-Za-z0-9_.:-]+)\[\z/
            state[:range_targets] << { target: Regexp.last_match(1),
                                       used: false }
          when /\Aindex:see\[(.*)\]\z/m
            emit_index_xref(target, Regexp.last_match(1), path)
          when /\A\[\[(.+)\]\]\z/
            emit_bookmark(target, Regexp.last_match(1), path)
          when /\Astem:\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\z/m
            emit_stem(target, Regexp.last_match(1), path)
          end
        end

        def start_index(state, closer, opener)
          state[:mode] = :index
          state[:closer] = closer
          state[:opener] = opener
          state[:depth] = 0
          state[:quote] = nil
          state[:buffer] = +""
          state[:level] = 0
          state[:levels] = [C::EmptyElements::IndexTermText.new]
          state[:started] = [false]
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

        # `index:see[primary,target]` (and the secondary/tertiary forms):
        # the index cross-reference the legacy macro emits. The positional
        # arguments are comma-separated; the last is the target term.
        def emit_index_xref(target, content, path)
          fields = split_top_level_commas(content).map { |field| unquote(field) }
          return if fields.empty?

          xref = C::ReferenceElements::IndexXrefElement.new(also: "false")
          xref.primary = plain_index_term(fields[0])
          xref.target = plain_index_term(fields.last)
          if fields.size > 2
            xref.secondary = plain_index_term(fields[1])
          end
          if fields.size > 3
            xref.tertiary = plain_index_term(fields[2])
          end
          append(target, "index-xref", xref)
        end

        def plain_index_term(text)
          term = C::EmptyElements::IndexTermText.new
          value = text.to_s.strip
          append_term_text(term, value) unless value.empty?
          term
        end

        def split_top_level_commas(text)
          fields = []
          current = +""
          depth = 0
          quote = nil
          text.each_char do |ch|
            if quote
              if (quote == '"' && ch == '"') || (quote == "“" && ch == "”")
                quote = nil
              end
              current << ch
            elsif ch == '"' || ch == "“"
              quote = ch
              current << ch
            elsif "([{".include?(ch)
              depth += 1
              current << ch
            elsif ")]}".include?(ch)
              depth -= 1 if depth.positive?
              current << ch
            elsif ch == "," && depth.zero?
              fields << current
              current = +""
            else
              current << ch
            end
          end
          fields << current
          fields
        end

        def unquote(text)
          text.to_s.strip.sub(/\A"(.*)"\z/m, "\\1")
        end

        def close_index(target, state, _path)
          flush_term_text(state, final: true)
          levels = state[:levels]
          used = state[:started]
          closer = state[:closer]
          to = pending_range_target(state)
          state[:mode] = :normal
          state[:closer] = nil
          state[:buffer] = +""
          return unless used[0]

          emit_visible_index_term(target, levels, used, closer)
          index = C::EmptyElements::IndexElement.new
          index.to = to if to
          index.primary = levels[0]
          index.secondary = levels[1] if used[1]
          index.tertiary = levels[2] if used[2]
          append(target, "index", index)
        end

        # `((term))` marks the enclosing text as an index term and keeps
        # the text visible; `(((term)))` is concealed.
        def emit_visible_index_term(target, levels, used, closer)
          return unless closer == :double

          used.each_with_index do |is_used, level|
            next unless is_used

            append_markup_text(target, ",") if level.positive?
            term_mixed_content(levels[level]).each do |item|
              if item.is_a?(String)
                append(target, "#text", item)
              else
                append(target, inline_element_name(item), item)
              end
            end
          end
        end

        def term_mixed_content(term)
          term.each_mixed_content.to_a
        end

        def inline_element_name(model)
          model.class.mappings_for(:xml).root_element.to_s
        end

        def pending_range_target(state)
          entry = state[:range_targets].reverse.find { |item| !item[:used] }
          return unless entry

          entry[:used] = true
          entry[:target]
        end

        def flush_markup_state(target, state, _path)
          return unless state[:mode] == :index

          # An unterminated index term: the source text stands as written.
          flush_term_text(state)
          text = state[:levels].each_with_index.filter_map do |term, level|
            next unless state[:started][level]

            Array(term.text).join
          end.join(",")
          append_markup_text(target, "#{state[:opener]}#{text}")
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
          elsif node.is_a?(CORE::ParagraphBlock)
            p = paragraph(node, path)
            if index_only_paragraph?(p)
              place_index_terms(parent, p)
            else
              append(parent, "p", p)
            end
          else
            super
          end
        end

        # The legacy index cleanup removes a paragraph that holds only index
        # terms: inside a block container the terms become children of that
        # container, otherwise they move into the preceding block.
        INDEX_TERM_CONTAINERS = [
          C::Lists::ListItem, C::Lists::DtElement, C::Lists::DdElement,
          C::Tables::TextTableCell, C::Tables::HeaderTableCell,
          C::MultiParagraph::QuoteBlock,
          C::MultiParagraph::AdmonitionBlock,
          C::AncillaryBlocks::ExampleBlock, C::AncillaryBlocks::FigureBlock,
          C::AncillaryBlocks::FormulaBlock,
          C::AncillaryBlocks::SourcecodeBlock, C::Blocks::NoteBlock,
        ].freeze

        def index_only_paragraph?(para)
          return false if Array(para.index).empty?

          items = para.each_mixed_content.to_a
          return false if items.nil?

          items.all? do |item|
            item.is_a?(String) ? item.strip.empty? :
              item.is_a?(C::EmptyElements::IndexElement)
          end
        end

        def place_index_terms(parent, para)
          indexes = Array(para.index)
          if INDEX_TERM_CONTAINERS.any? { |klass| parent.is_a?(klass) } &&
             accepts_element?(parent, "index")
            indexes.each { |index| append(parent, "index", index) }
            return
          end

          previous = previous_block(parent)
          if previous && accepts_element?(previous, "index")
            indexes.each { |index| append(previous, "index", index) }
            return
          end

          append(parent, "p", para)
        end

        def previous_block(parent)
          parent.each_mixed_content.to_a.reverse.find do |item|
            !item.is_a?(String)
          end
        end

        def accepts_element?(node, name)
          mapping = node.class.mappings_for(:xml)
          mapping && mapping.elements.any? { |rule| rule.name.to_s == name }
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

        # The flavor's boilerplate template (the legacy boilerplate
        # cleanup converts the template into <boilerplate> statements).
        BOILERPLATE_STATEMENTS = {
          "copyright-statement" => :copyright_statement,
          "license-statement" => :license_statement,
          "legal-statement" => :legal_statement,
          "feedback-statement" => :feedback_statement,
        }.freeze

        def boilerplate_for(root)
          template = boilerplate_template_path
          return nil unless template

          source = File.read(template)
          year = Array(root.bibdata&.copyright).first&.from
          source = source.gsub(/\{\{\s*docyear\s*\}\}/, year.to_s)
          core = ::Metanorma::Document::Builder::Source.parse(
            source, format: :asciidoc, resolve_includes: false
          )
          lines = source.lines
          result = ::Metanorma::Standoc::Document::Boilerplate.new
          Array(core.children).each_with_index do |section, index|
            next unless section.is_a?(CORE::SectionElement)

            add_boilerplate_statement(result, section, lines,
                                      "document/boilerplate/#{index}")
          end
          result
        end

        def boilerplate_template_path
          language = @node&.attr("language").to_s
          language = "en" if language.empty?
          path = File.join(__dir__, "..",
                           "boilerplate-#{language}.adoc")
          File.file?(path) ? path : nil
        end

        def add_boilerplate_statement(result, node, lines, path)
          attribute = BOILERPLATE_STATEMENTS[node.title.to_s.strip]
          return unless attribute

          statement = boilerplate_content_section(node, lines, path)
          case attribute
          when :copyright_statement then result.copyright_statement = [statement]
          when :license_statement then result.license_statement = [statement]
          when :legal_statement then result.legal_statement = [statement]
          when :feedback_statement then result.feedback_statement = [statement]
          end
        end

        def boilerplate_content_section(node, lines, path)
          section = S::ContentSection.new
          Array(node.children).each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(CORE::SectionElement)
              section.subsection = Array(section.subsection) +
                [boilerplate_clause(child, lines, at)]
            elsif child.is_a?(CORE::ParagraphBlock)
              append(section, "p", boilerplate_paragraph(child, lines, at))
            else
              block(section, child, at)
            end
          end
          section
        end

        def boilerplate_clause(node, lines, path)
          clause = S::ContentSection.new(id: id(node, path),
                                         obligation: "normative")
          title = substitute_attributes(node.title.to_s).strip
          unless title.empty?
            clause.title = boilerplate_title(title, node, "#{path}/title")
          end
          Array(node.children).each_with_index do |child, index|
            at = "#{path}/#{index}"
            if child.is_a?(CORE::ParagraphBlock)
              append(clause, "p", boilerplate_paragraph(child, lines, at))
            else
              block(clause, child, at)
            end
          end
          clause
        end

        def boilerplate_title(text, node, path)
          title = C::Inline::TitleWithAnnotationElement.new(id: id(node, path))
          inline_markup_text(title, text, new_markup_state, path)
          title
        end

        def boilerplate_paragraph(node, lines, path)
          para = paragraph(node, path)
          alignment = boilerplate_alignment(node, lines)
          para.alignment = alignment if alignment
          para
        end

        # Ceradoc drops the paragraph block attribute list; the template's
        # `[align=center]` paragraph still records its source line.
        def boilerplate_alignment(node, lines)
          line = node.source_line.to_i
          [lines[line - 1], lines[line - 2]].compact.each do |text|
            match = /\A\[align=([a-zA-Z]+)\]\s*\z/.match(text.to_s.strip)
            return match[1] if match
          end
          nil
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
