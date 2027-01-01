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
        autoload :Preface, "#{__dir__}/builder/preface"

        include Preface

        # The legacy BIPM pipeline orders the <UnitsML> extension ahead of
        # <presentation-metadata> in <metanorma-extension>.
        def metanorma_extension(root)
          base = super
          extension = Metanorma::Bipm::Document::MetanormaExtension.new
          extension.semantic_metadata = base.semantic_metadata
          extension.unitsml = base.unitsml if base.unitsml
          extension.presentation_metadata = base.presentation_metadata
          extension.attachment = base.attachment unless
            Array(base.attachment).empty?
          extension.table = base.table unless Array(base.table).empty?
          extension.source_highlighter_css = base.source_highlighter_css if
            base.source_highlighter_css
          extension.metanorma = base.metanorma if base.metanorma
          extension
        end

        def build_body(root, body)
          @named_footnote_nodes = {}
          @named_footnote_sources = {}
          initialize_section_state
          @preface_items = {}
          @preface_clauses = []
          @preamble_foreword = nil
          root.sections ||= S::Sections.new
          root.sections.clause ||= []
          preload_bibliographies(root, body)

          leading = preamble_blocks(body)
          preamble = {}.compare_by_identity
          leading.each { |node| preamble[node] = true }
          add_foreword(leading) if preamble_content?(leading)

          body.each_with_index do |node, index|
            next if comment?(node) || preamble[node]

            at = "document/#{index}"
            case node
            when CORE::Bibliography
              next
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
          add_preface(root)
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

        # The percent-suffixed cross-reference tokens the BIPM flavor
        # reads as xref flags.
        def xref_flag_names
          %w(pagenumber nosee nopage)
        end

        private

        def published_stages
          Array(Metanorma::Bipm.configuration.published_stages)
            .map(&:to_s)
        end

        def add_section(root, node, path)
          case section_style(node)
          when "preface"
            add_preface_section(root, node, path)
          when "appendix"
            append(root, "annex", annex_section(node, path))
          when "bibliography"
            add_bibliography_section(root, node, path)
            return
          else
            add_body_section(root, node, path)
          end
          flush_hoisted_sections(root)
        end

        # A top-level section outside the preface, appendix and bibliography
        # styles: the preface-titled sections collected in the preface while
        # the document is still in its preface, the terms section, and the
        # clauses otherwise.
        def add_body_section(root, node, path)
          type = top_section_type(node)
          if attribute_value(node, "style") == "abstract"
            add_preface_item(root, node, path, :abstract)
          elsif type == "terms and definitions"
            add_terms_section(root, node, path)
          elsif (kind = Preface::PREFACE_ELEMENTS[type])
            add_preface_item(root, node, path, kind)
          else
            append(root.sections, "clause", clause_section(node, path))
          end
        end

        # Include resolution nests a level-1 section under the enclosing
        # level-1 section; in AsciiDoc an `[appendix]` heading after an
        # appendix body closes the parent, so the included appendix is a
        # sibling annex. The hoisted sections are appended after the
        # section whose children named them.
        def hoisted_section?(child, parent)
          child.is_a?(CORE::SectionElement) &&
            parent.is_a?(CORE::SectionElement) &&
            section_style(child) == "appendix"
        end

        def flush_hoisted_sections(root)
          while (hoisted = @hoisted_sections&.shift)
            add_section(root, hoisted[0], hoisted[1])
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

        def clause_section(node, path, toc: false, obligation: "normative")
          section = S::ClauseSection.new
          section.clause = []
          inherited = obligation.to_s.empty? ? "normative" : obligation
          section_identity(section, node, obligation: inherited)
          toc = true if section.type.to_s == "toc"
          section.title = section_title(node)
          add_section_children(section, node, path, toc ? :toc : :clause)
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
          authored = attribute_value(node, "obligation").to_s
          section.obligation = authored.empty? ? obligation : authored
          type = attribute_value(node, "type")
          type = clause_type_attribute(section, node) if type.to_s.empty?
          if type && !type.empty? && section.class.attributes.key?(:type)
            section.type = type
          end
          if section.class.attributes.key?(:unnumbered) && unnumbered_section?(node)
            section.unnumbered = true
          end
          section
        end

        # The legacy Standoc section type: a level-1 clause whose title
        # names a declared clause type carrying a `type` attribute (Scope ->
        # type="scope"). The Introduction title is streamlined to a plain
        # clause in BIPM.
        def clause_type_attribute(section, node)
          return nil unless section.is_a?(S::ClauseSection)
          return nil unless node.respond_to?(:level) && node.level.to_i == 1

          title = substitute_attributes(node.title.to_s)
          declared = ::Metanorma::Document::ClauseTypes.default.type_for(
            title, language: document_language,
          )
          return nil unless declared && declared.element == "clause"

          declared.attributes["type"]
        end

        def unnumbered_section?(node)
          style = attribute_value(node, "style").to_s
          style.include?("%unnumbered") || style.split(",").include?("unnumbered") ||
            attribute_value(node, "unnumbered") == "true"
        end

        def section_title(node)
          element = C::Inline::TitleWithAnnotationElement.new(
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          title_nodes = node.is_a?(CORE::Bibliography) ? [] : Array(node.title_children)
          unless title_nodes.empty?
            inline_content(element, node, "title", children: title_nodes)
            return nil if empty_title?(element)

            return element
          end

          title = node.title.to_s
          title = attribute_value(node, "title").to_s if title.empty?
          value = substitute_attributes(title)
          return nil if value.strip.empty?

          inline_markup_text(element, value, new_markup_state, "title")
          element
        end

        def add_section_children(parent, node, path, kind)
          Array(node.children).each_with_index do |child, index|
            next if comment?(child)

            at = "#{path}/children/#{index}"
            if hoisted_section?(child, node)
              (@hoisted_sections ||= []) << [child, at]
            elsif child.is_a?(CORE::SectionElement) ||
               (child.is_a?(CORE::HeaderElement) && !child.document_title?)
              append(parent, "clause",
                     subsection(child, at, kind, parent.obligation.to_s))
            elsif child.is_a?(CORE::Bibliography)
              add_bibliography(@root, child, at)
            elsif kind == :toc && child.is_a?(CORE::ListBlock) &&
                  child.marker_type == "unordered"
              wrap_toc_list(parent, child, at)
            else
              block(parent, child, at)
            end
          end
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

        def subsection(node, path, kind, obligation = "normative")
          case kind
          when :preface then preface_section(node, path)
          when :toc
            clause_section(node, path, toc: true, obligation: obligation)
          else clause_section(node, path, obligation: obligation)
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
        # Resolve the document's bibliography before the body: a
        # cross-reference to a bibliography anchor becomes an eref with the
        # entry's citeas, wherever the reference appears in the document.
        def preload_bibliographies(root, body)
          body.each_with_index do |node, index|
            next unless node.is_a?(CORE::Bibliography)

            add_bibliography(root, node, "document/#{index}")
          end
        end

        def add_bibliography(root, node, path)
          root.bibliography ||= S::BibliographySection.new
          root.bibliography.references ||= []
          section = S::StandardReferencesSection.new(
            id: "_#{Metanorma::Utils.random_uuid}",
            normative: false,
            obligation: "informative",
          )
          section.title = section_title(node)
          entries = Array(node.entries).reject do |entry|
            hidden_bibliography_entry?(entry)
          end
          section.references = entries.each_with_index.map do |entry, index|
            track_refid(entry.anchor_name)
            resolve_bibliography_entry(entry, "#{path}/#{index}")
          end
          append(root.bibliography, "references", section)
        end

        def hidden_bibliography_entry?(entry)
          entry.anchor_name.to_s.start_with?("(hidden)") ||
            entry.document_id.to_s.start_with?("hidden(")
        end

        def resolve_bibliography_entry(entry, path)
          unsupported(entry, path, "bibliographic URL") if entry.url
          item = bibliography_resolver.resolve(entry)
          apply_reference_options(item, entry)
          apply_bibliography_defaults(item)
          smartformat_bibliography_item(item)
          bibitems[entry.anchor_name.to_s] = item
          item
        end

        def apply_bibliography_defaults(item)
          if Array(item.language).empty?
            item.language = [document_language]
          end
          if Array(item.script).empty?
            item.script = [document_script]
          end
        end

        def document_script
          script = @node&.attr("script").to_s
          script.empty? ? @converter&.script.to_s : script
        end

        # The citation code options the unfetched reference renderer
        # applies: suppress_identifier for dropid(), and the repository
        # document identifier for repo:.
        def apply_reference_options(item, entry)
          code = @converter&.analyse_ref_code(entry.document_id.to_s) || {}
          if code[:dropid]
            item.suppress_identifier = true
          end
          if code[:type].to_s == "repo" && code[:key]
            docid = ::Relaton::Bib::Docidentifier.new(
              type: "repository", content: code[:key].to_s,
            )
            item.docidentifier = Array(item.docidentifier) + [docid]
          end
        end

        # The citeas of a reference: the selected docidentifier content,
        # with the BIPM-long docidentifier when the entry carries one.
        def reference_citation(target)
          item = bibitems[target.to_s]
          return nil unless item

          docid = select_bibitem_docidentifier(
            item, reference_eref_style(target),
          )
          return nil unless docid

          format_bibitem_docidentifier(docid)
        end

        def reference_eref_style(target)
          item = bibitems[target.to_s]
          return nil unless item

          "BIPM-long" if Array(item.docidentifier).any? do |docid|
            docid.type.to_s == "BIPM-long"
          end
        end

        def select_bibitem_docidentifier(item, type = nil)
          docids = Array(item.docidentifier)
          docids = docids.select { |d| d.type.to_s == type } if type
          language = document_language
          docids.find { |d| d.type.to_s == "metanorma" } ||
            docids.find { |d| d.primary && d.language.to_s == language } ||
            docids.find { |d| d.primary && d.language.to_s.empty? } ||
            docids.find { |d| d.primary } ||
            docids.find { |d| d.type.to_s != "DOI" && d.language.to_s == language } ||
            docids.find { |d| d.type.to_s != "DOI" && d.language.to_s.empty? } ||
            docids.find { |d| d.type.to_s != "DOI" }
        end

        DOCID_PREFIX_OMISSIONS = %w(
          ISO IEC IEV ITU W3C BIPM BIPM-long NIST BSI CEN EASC csd
          metanorma repository metanorma-ordinal author-date title
          biblio-tag-display
        ).freeze

        def format_bibitem_docidentifier(docid)
          type = docid.type.to_s
          content = docid.content.to_s
          if type == "metanorma"
            return /\A\d+\z/.match?(content) && !/\A\[.*\]\z/.match?(content) ?
              "[#{content}]" : content
          end
          text = content
          if !type.empty? && !DOCID_PREFIX_OMISSIONS.include?(type) &&
             !/\A#{Regexp.escape(type)}\b/.match?(content)
            text = "#{type} #{content}"
          end
          docid_nbsp(text)
        end

        def docid_nbsp(text)
          text.split(/(<[^>]+>)/).map.with_index do |part, index|
            index.even? ? part.gsub(" ", "\u00a0") : part
          end.join
        end

        def document_language
          language = @node&.attr("language").to_s
          language.empty? ? @converter&.lang.to_s : language
        end

        def bibliography_resolver
          @bibliography_resolver ||=
            ::Metanorma::Document::Builder::Bibliography.new(
              @converter, @node,
              stem_renderer: method(:bibliography_stem_markup),
            )
        end

        def bibliography_stem_markup(node)
          stem_element(node, "false", "bibliography")
            .to_xml(indent: 0).sub(/\A<\?xml[^>]*\?>\s*/, "")
        end

        # Bibliography entry footnotes live in the formatted reference
        # markup string, outside the serialized footnote walk: number those
        # against the document's footnote signatures after the body.
        def renumber_footnotes(root)
          super
          renumber_bibliography_markup_footnotes(root)
        end

        def renumber_bibliography_markup_footnotes(root)
          seen = {}
          counter = 0
          walk_serialized(root) do |node|
            next unless node.is_a?(C::Inline::FnElement)

            reference = node.reference.to_s
            next unless reference.match?(/\A\d+\z/)

            seen[footnote_signature(node)] ||= reference
            counter = [counter, reference.to_i].max
          end
          ::Metanorma::Document::SiteModel::ModelWalker.each_reference_item(root) do |item|
            formatted = item.formattedref
            next unless formatted &&
              formatted.content.to_s.include?("<fn")

            formatted.content =
              renumber_markup_fn_references(formatted.content.to_s, seen) do
                counter += 1
                counter.to_s
              end
          end
        end

        def renumber_markup_fn_references(markup, seen)
          markup.gsub(%r{<fn\b[^>]*>.*?</fn>}m) do |fn|
            signature = bibliography_markup_footnote_signature(fn)
            seen[signature] ||= yield
            open_tag = fn[/\A<fn\b[^>]*>/]
            updated = open_tag.sub(/\breference="[^"]*"/,
                                   %(reference="#{seen[signature]}"))
            fn.sub(open_tag, updated)
          end
        end

        def bibliography_markup_footnote_signature(fn)
          inner = fn.sub(/\A<fn\b[^>]*>/m, "").sub(%r{</fn>\z}m, "")
          text = ::Metanorma::Utils.unescape_html(
            inner.gsub(/<[^>]+>/, ""),
          )
          text.gsub(/\s+/, " ").strip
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
          Bibdata.build(@node, converter: @converter,
                              stem_renderer: method(:title_stem_markup))
        end

        def title_stem_markup(content)
          node = CORE::StemElement.new(content: content, stem_type: "asciimath")
          stem_element(node, "false", "title")
            .to_xml(indent: 0).sub(/\A<\?xml[^>]*\?>\s*/, "")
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
          name = table_name_element(node, path)
          result.name = name if name
          result.unnumbered = true if name.nil? && unnumbered_option?(node)
          unsupported(node, path, "table grid") if node.grid
          table_colgroup(result, node)
          rows = Array(node.rows)
          recover_table_cell_specifiers(rows)
          header_count = table_header_rows(node, rows)
          head_rows = rows[0, header_count]
          body_rows = rows[header_count..].to_a
          previous_columns = @table_columns
          @table_columns = Array(node.cols).map(&:to_s)
          with_footnote_scope(Object.new) do
            if head_rows.any?
              result.thead = table_section(head_rows, node, path, 0,
                                           header: true)
            end
            if body_rows.any?
              result.tbody = table_section(body_rows, node, path, header_count,
                                           header: false)
            end
          end
          result
        ensure
          @table_columns = previous_columns
        end

        def table_name_element(node, path)
          title = substitute_attributes(node.title.to_s)
          return nil if title.strip.empty?

          title_name_element(title, "#{path}/name")
        end

        # The legacy table colgroup is emitted only for an explicit numeric
        # column specification (`cols="2,1"`).
        def table_colgroup(result, node)
          cols = Array(node.cols).map(&:to_s)
          return unless cols.size > 1 && cols.all? { |col| /\A\d+\z/.match?(col) }

          result.colgroup = C::Tables::ColGroupElement.new(col: cols.map do |width|
            C::Tables::ColElement.new(width: width)
          end)
        end

        # The header rows the source front end identified: the explicit
        # header option/rows, or the AsciiDoc implicit header row (a
        # single-line first row followed by a blank line).
        def table_header_rows(_node, rows)
          count = 0
          count += 1 while count < rows.size &&
            rows[count].respond_to?(:header) && rows[count].header
          count
        end

        # Cell specifier recovery runs in the core table transform before the
        # table grid is rebuilt from the spans; keep this path for tables the
        # builder receives unpaired.
        def recover_table_cell_specifiers(rows)
          ::Metanorma::Document::Builder::Source::AsciiDoc::Tables
            .recover_cell_specifiers(rows)
        end

        def table_section(rows, node, path, offset, header:)
          section = header ? C::Tables::TableHeadSection.new :
            C::Tables::TableBodySection.new
          rows.each_with_index do |row, i|
            row_index = offset + i
            tr = C::Tables::TextTableRow.new(
              id: id(row, "#{path}/row/#{row_index}"),
            )
            # The legacy column specification is read by the cell's position
            # in the row, not by the column a preceding colspan advances to.
            Array(row.cells).each_with_index do |cell, j|
              append_table_cell(tr, row, cell,
                                "#{path}/#{row_index}/#{j}",
                                header: header, column: j)
            end
            append(section, "tr", tr)
          end
          section
        end

        # The AsciiDoc column specification of a table column (`2`, `^`,
        # `1a`, `^1a`): the alignment and cell style it gives the column's
        # cells that carry no specifier of their own.
        def column_spec(column)
          column.nil? || @table_columns.nil? ? "" :
            @table_columns[column].to_s
        end

        def column_alignment(column)
          token = column_spec(column).sub(/\A\.[<^>]/, "")
          case token[/[<>^]/]
          when "<" then "left"
          when "^" then "center"
          when ">" then "right"
          end
        end

        COLUMN_CELL_STYLES = { "a" => "asciidoc", "h" => "h" }.freeze

        def column_style(column)
          COLUMN_CELL_STYLES[column_spec(column)[/([a-z])\z/, 1]]
        end

        def table_cell_style(cell, column)
          style = cell.style.to_s
          style.empty? ? column_style(column).to_s : style
        end

        # The typographic substitutions the legacy text cleanup applies to
        # every text node; the source's `&nbsp;` entity is a plain space in
        # the semantic XML, and the escaped plus of ion charges (`\+`) is a
        # plain plus.
        def smart_text(text)
          super(text.to_s.gsub("&nbsp;", " ").gsub("\\+", "+"))
        end

        # The AsciiMath source escapes a literal plus with a backslash
        # (`stem:["Hg"^\+]`); the escaped character reaches the notation
        # parser as the plain character.
        def stem_element(node, block, path)
          if node.is_a?(CORE::StemElement) &&
             node.content.to_s.include?("\\+")
            node = CORE::StemElement.new(
              content: node.content.to_s.gsub("\\+", "+"),
              stem_type: node.stem_type,
            )
          end
          super
        end

        # The BIPM source writes its TOC tabs as `pass:[<tab/>]` raw inline
        # passthroughs. The known tab and break markup become their inline
        # models; any other raw markup is kept as text.
        def inline(parent, node, path)
          if node.is_a?(CORE::RawInlineElement)
            raw_inline(parent, node, path)
          elsif node.is_a?(CORE::FootnoteElement) &&
                reuse_named_footnote(parent, node, path)
            nil
          elsif typed_index_xref?(node)
            emit_index_xref(parent, node.content.to_s, path,
                            also: index_xref_also(node))
          elsif typed_index_term?(node)
            emit_typed_index(parent, node, path)
          else
            super
          end
        end

        # A footnote the source front end parsed as an element: a named
        # definition is recorded so a later reference (`footnote:name[]`)
        # repeats its content, as the legacy parser resolves the named
        # footnote reference to the definition's text.
        def reuse_named_footnote(parent, node, path)
          name = node.target.to_s
          content = node.content.to_s
          unless name.empty?
            @seen_footnote_targets ||= {}
            if @seen_footnote_targets[name]
              children = Array(node.children)
              unless children.empty?
                with_suppressed_index_terms do
                  emit_footnote_nodes(parent, children, name, path)
                end
                return true
              end
              unless content.strip.empty?
                with_suppressed_index_terms do
                  emit_footnote(parent, content, path, name: name)
                end
                return true
              end
            end
            @seen_footnote_targets[name] = true
            unless content.strip.empty?
              (@named_footnote_sources ||= {})[name] = content
              return false
            end

            if (nodes = @named_footnote_nodes&.[](name))
              with_suppressed_index_terms do
                emit_footnote_nodes(parent, nodes, name, path)
              end
              return true
            end
            if (source = @named_footnote_sources&.[](name))
              with_suppressed_index_terms do
                emit_footnote(parent, source, path, name: name)
              end
              return true
            end
          end
          false
        end

        INDEX_TERM_FORMATS = %w[index-visible index-concealed
                                 index-range].freeze

        def typed_index_term?(node)
          node.is_a?(CORE::InlineElement) &&
            INDEX_TERM_FORMATS.include?(node.resolve_format_type)
        end

        # A typed index term the source front end carries: its term text is
        # split into the comma-separated levels (the quotes around a level
        # removed) and its inline markup (stems) kept in the level; a
        # visible term stays in the text.
        def emit_typed_index(parent, node, path)
          return if suppress_index_terms?

          levels, used = typed_index_levels(node, path)
          return unless used[0]

          emit_visible_index_term(
            parent, levels, used,
            node.resolve_format_type == "index-visible" ? :double : :triple
          )
          index = C::EmptyElements::IndexElement.new
          index.to = node.target.to_s unless node.target.to_s.empty?
          index.primary = levels[0]
          index.secondary = levels[1] if used[1]
          index.tertiary = levels[2] if used[2]
          append(parent, "index", index)
        end

        def suppress_index_terms?
          @suppress_index_terms == true
        end

        def with_suppressed_index_terms
          saved = @suppress_index_terms
          @suppress_index_terms = true
          yield
        ensure
          @suppress_index_terms = saved
        end

        def typed_index_levels(node, path)
          state = {
            level: 0, depth: 0, quote: nil, buffer: +"",
            levels: [C::EmptyElements::IndexTermText.new], started: [false],
          }
          children = Array(node.children)
          if children.empty?
            typed_index_text(node.content.to_s, state, path)
          else
            children.each_with_index do |child, index|
              at = "#{path}/#{index}"
              if child.is_a?(CORE::TextContent)
                typed_index_text(child.text.to_s, state, path)
              else
                flush_term_text(state)
                container = index_term_container(state)
                inline(container, child, at)
                state[:started][state[:level]] = true
              end
            end
          end
          flush_term_text(state, final: true)
          [state[:levels], state[:started]]
        end

        # The comma levels and nested stems of a typed index term's text:
        # the same rules as the source-markup scanner (quotes protect
        # commas, parenthesised text stays in its level).
        def typed_index_text(text, state, path)
          scanner = StringScanner.new(text.to_s)
          until scanner.eos?
            if scanner.check(STEM_TOKEN)
              token = scanner.scan(STEM_TOKEN)
              flush_term_text(state)
              content = token[/\Astem:\[(.*)\]\z/m, 1]
              emit_stem(index_term_container(state), content, path)
              state[:started][state[:level]] = true
              next
            end

            ch = scanner.getch
            if ch == "("
              state[:depth] += 1
              state[:buffer] << ch
            elsif ch == ")"
              state[:depth] -= 1 if state[:depth].positive?
              state[:buffer] << ch
            elsif ch == "," && state[:depth].zero? && state[:quote].nil? &&
                  state[:level] < 2
              flush_term_text(state, final: true)
              state[:level] += 1
              state[:levels][state[:level]] ||=
                C::EmptyElements::IndexTermText.new
              state[:started][state[:level]] ||= false
            else
              track_term_quote(state, ch)
              state[:buffer] << ch
            end
          end
        end

        # The AsciiDoc source front end resolves the `index:see[...]` macro
        # to a typed inline element; its target selects the cross-reference
        # kind (`see` is an index see reference, any other `seealso`).
        def typed_index_xref?(node)
          node.is_a?(CORE::InlineElement) &&
            node.resolve_format_type == "index"
        end

        def index_xref_also(node)
          node.target.to_s == "see" ? "false" : "true"
        end

        def raw_inline(parent, node, path)
          content = node.content.to_s.strip
          case content
          when "<tab/>", "<tab />"
            append(parent, "tab", C::Inline::TabElement.new)
          when "<br/>", "<br />", "+"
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
        MARKUP_TOKEN = /\(\(\(|\(\(|footnote:[A-Za-z0-9_-]*\[(?:[^\[\]]|\[[^\[\]]*\])*\]|index-range:[A-Za-z0-9_.:-]+\[|index:see\[[^\]]*\]|\[\[[^\[\]]+\]\]|stem:\[(?:[^\[\]]|\[[^\[\]]*\])*\]|\]/m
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
            skip_until = nil
            children.each_with_index do |child, index|
              next if skip_until && index <= skip_until

              at = "#{path}/#{index}"
              if (repair = repair_legacy_index(child, children[index + 1]))
                state[:range_targets] << { target: child.target, used: false }
                inline_markup_text(target, repair[0], state, at)
                unless repair[1].empty?
                  inline_markup_text(target, repair[1], state,
                                     "#{path}/#{index + 1}")
                end
                skip_until = index + 1
              elsif child.is_a?(CORE::TextContent)
                if state[:mode] != :index &&
                   (span = split_footnote(children, index))
                  prefix = span[:prefix].sub(/\s+\z/, "")
                  unless prefix.empty?
                    inline_markup_text(target, prefix, state, at)
                  end
                  emit_footnote_nodes(target, span[:nodes], span[:name], at)
                  unless span[:suffix].empty?
                    inline_markup_text(target, span[:suffix], state,
                                       "#{path}/#{span[:last]}/suffix")
                  end
                  skip_until = span[:last]
                else
                  text = child.text.to_s
                  if footnote_node?(children[index + 1])
                    text = text.sub(/\s+\z/, "")
                  end
                  inline_markup_text(target, text, state, at)
                end
              elsif state[:mode] == :index
                index_child(state, child, at)
              else
                inline(target, child, at)
                if child.is_a?(CORE::HardLineBreakElement) &&
                   children[index + 1].is_a?(CORE::TextContent)
                  append_markup_text(target, " ")
                end
              end
            end
            flush_markup_state(target, state, path)
          end
        end

        # The source front end truncates an `index-range:target[...]` macro
        # whose term nests a bracket macro (a stem) at the inner `]`: the
        # element keeps the markup up to that bracket and the next text
        # run keeps the closers and the macro's closing `]`. Joining them
        # restores the legacy markup for the scanner.
        def repair_legacy_index(node, following)
          return nil unless node.is_a?(CORE::InlineElement)
          return nil unless node.resolve_format_type == "index-range"
          return nil unless following.is_a?(CORE::TextContent)

          content = node.content.to_s
          return nil unless content.include?("((") &&
            content.count("[") > content.count("]")

          match = /\A([^\]]*\])(.*)\z/m.match(following.text.to_s)
          return nil unless match

          [content + "]" + match[1][0...-1], match[2]]
        end

        # The source front end leaves a `footnote:name[content]` whose
        # content nests markup (a stem, a cross-reference) as literal text
        # in the opening text run, with the nested markup and the closing
        # run as following siblings. The footnote's content is rebuilt from
        # the sibling nodes between the opener and its matching `]`.
        FOOTNOTE_OPENER = /footnote:([A-Za-z0-9_-]*)\[/m

        def split_footnote(children, index)
          child = children[index]
          return nil unless child.is_a?(CORE::TextContent)

          text = child.text.to_s
          position = 0
          while (match = FOOTNOTE_OPENER.match(text, position))
            after = match.end(0)
            tail = text[after..] || ""
            balance = 1 + tail.count("[") - tail.count("]")
            return collect_split_footnote(children, index, text, match) if balance.positive?

            position = after
          end
          nil
        end

        def collect_split_footnote(children, index, text, match)
          name = match[1]
          prefix = text[0...match.begin(0)]
          balance = 1
          nodes = []
          buffer = +""
          last = index
          suffix = +""
          found = false
          current = text[match.end(0)..] || ""
          loop do
            stop = false
            current.each_char.with_index do |ch, position|
              if ch == "["
                balance += 1
                buffer << ch
              elsif ch == "]"
                balance -= 1
                if balance.zero?
                  suffix = current[(position + 1)..] || ""
                  found = true
                  stop = true
                  break
                end
                buffer << ch
              else
                buffer << ch
              end
            end
            nodes << CORE::TextContent.new(text: buffer.dup) unless buffer.empty?
            buffer = +""
            break if stop

            last += 1
            break if last >= children.length

            nxt = children[last]
            if nxt.is_a?(CORE::TextContent)
              current = nxt.text.to_s
            else
              nodes << nxt
              current = ""
            end
          end
          return nil unless found

          { prefix: prefix, name: name, nodes: nodes, suffix: suffix,
            last: last }
        end

        def new_markup_state
          { mode: :normal, depth: 0, quote: nil, buffer: +"", opener: nil,
            closer: nil, levels: [], started: [], range_targets: [] }
        end

        def append_markup_text(target, text)
          return if text.empty?

          text = ::Metanorma::Document::Builder::Source::AsciiDoc::Replacements
            .apply(text) if @asciidoc_replacements
          append(target, "#text", smart_text(text))
        end

        # A table cell's text arrives from Ceradoc's flat cell model: the
        # source adapter's typography leaves table cell runs for the cell
        # front end to process, so the AsciiDoc replacement characters
        # (copyright, registered, trademark, dashes, ellipsis, arrows) are
        # applied to the cell's plain text runs here, after the raw inline
        # markup is split out.
        def with_asciidoc_replacements
          previous = @asciidoc_replacements
          @asciidoc_replacements = true
          yield
        ensure
          @asciidoc_replacements = previous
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
          append(container, "#text",
                 smart_text(::Metanorma::Utils.unescape_html(text)))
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
          when /\Afootnote:([A-Za-z0-9_-]*)\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\z/m
            emit_footnote(target, Regexp.last_match(2), path,
                          name: Regexp.last_match(1))
          when /\Astem:\[((?:[^\[\]]|\[[^\[\]]*\])*)\]\z/m
            emit_stem(target, Regexp.last_match(1), path)
          end
        end

        # A footnote the source front end left as literal text (a note
        # carrying nested markup in a table cell or list item): its content
        # is parsed through the source front end into the footnote's
        # paragraph. A named footnote's content is remembered so a later
        # reference to the name repeats it.
        def emit_footnote(target, content, path, name: nil)
          if content.to_s.strip.empty?
            emit_named_footnote_reuse(target, name, path)
            return
          end

          @named_footnote_sources ||= {}
          @named_footnote_sources[name] = content.to_s unless name.to_s.empty?
          fn = C::Inline::FnElement.new(
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          core = ::Metanorma::Document::Builder::Source.parse(
            content.to_s, format: :asciidoc
          )
          blocks = Array(core.children).reject do |child|
            child.is_a?(CORE::HeaderElement) || comment?(child)
          end
          if blocks.any? &&
             blocks.all? { |child| child.is_a?(CORE::ParagraphBlock) }
            blocks.each_with_index do |para, index|
              append(fn, "p",
                     paragraph(para, "#{path}/fn/#{index}", authored: false))
            end
          else
            para = CORE::ParagraphBlock.new(content: content.to_s)
            append(fn, "p", paragraph(para, "#{path}/fn", authored: false))
          end
          fn.reference = footnote_reference(fn)
          append(target, "fn", fn)
        end

        # A footnote built from the sibling nodes its source markup spans
        # (the opener and closer are literal text runs around the nested
        # inline markup).
        def emit_footnote_nodes(target, nodes, name, path)
          unless name.to_s.empty?
            (@named_footnote_nodes ||= {})[name.to_s] = nodes
          end
          fn = C::Inline::FnElement.new(
            id: "_#{Metanorma::Utils.random_uuid}",
          )
          para = CORE::ParagraphBlock.new
          append(fn, "p",
                 paragraph(para, "#{path}/fn/#{fn.id}", authored: false,
                                                      children: nodes))
          fn.reference = footnote_reference(fn)
          append(target, "fn", fn)
        end

        def emit_named_footnote_reuse(target, name, path)
          return if name.to_s.empty?

          if (nodes = @named_footnote_nodes&.[](name))
            with_suppressed_index_terms do
              emit_footnote_nodes(target, nodes, name, path)
            end
          elsif (source = @named_footnote_sources&.[](name))
            with_suppressed_index_terms do
              emit_footnote(target, source, path, name: name)
            end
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
        def emit_index_xref(target, content, path, also: "false")
          fields = split_top_level_commas(content).map { |field| unquote(field) }
          return if fields.empty?

          xref = C::ReferenceElements::IndexXrefElement.new(also: also)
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

          return if suppress_index_terms?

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
          if node.is_a?(CORE::ListBlock)
            if (target = nested_list_target(parent, node))
              list_block(target, node, path)
            elsif (previous = mergeable_list(parent, node))
              merge_list_block(previous, node, path)
            else
              super
            end
          elsif node.is_a?(CORE::PassBlock)
            pass_formula_block(parent, node, path)
          elsif node.is_a?(CORE::ParagraphBlock)
            if variant_title_paragraph?(node)
              append(parent, "variant-title",
                     variant_title_element(node, path))
            else
              p = paragraph(node, path)
              if index_only_paragraph?(p)
                place_index_terms(parent, p)
              else
                append(parent, "p", p)
              end
            end
          else
            super
          end
        end

        def paragraph(node, path, authored: true, children: nil)
          para = super
          alignment = node.attr("align").to_s
          para.alignment = alignment unless alignment.empty?
          para
        end

        # Legacy id_attr: an authored block anchor is the element's
        # `anchor`, while its id is a generated UUID.
        def container_block(parent, node, path)
          authored = node.id.to_s
          result = super
          apply_block_anchor(result, authored)
        end

        def apply_block_anchor(result, authored)
          return result if authored.empty?
          return result unless result.id.to_s == authored
          return result unless result.is_a?(C::AncillaryBlocks::ExampleBlock) ||
            result.is_a?(C::AncillaryBlocks::FigureBlock) ||
            result.is_a?(C::MultiParagraph::QuoteBlock)

          result.anchor = authored
          result.id = "_#{Metanorma::Utils.random_uuid}"
          result
        end

        ORDERED_LIST_TYPES = {
          "arabic" => "arabic",
          "loweralpha" => "alphabet",
          "upperalpha" => "alphabet_upper",
          "lowerroman" => "roman",
          "upperroman" => "roman_upper",
        }.freeze

        def definition_list_block(parent, node, path)
          list = C::Lists::DefinitionList.new(id: id(node, path))
          Array(node.items).each_with_index do |item, i|
            terms = Array(item.terms)
            terms = [item.term] if terms.empty?
            terms.each_with_index do |term, j|
              # The parsed term children belong to the item's first term.
              children = j.zero? ? Array(item.term_children) : []
              dt = definition_term_element(term, item,
                                           "#{path}/#{i}/dt/#{j}",
                                           children: children)
              append(list, "dt", dt)
            end
            dd = C::Lists::DdElement.new(
              id: id(item, "#{path}/#{i}/dd"),
            )
            definitions = Array(item.definitions)
            if definitions.empty? && !Array(item.definition_children).empty?
              definitions = [""]
            end
            definitions.each_with_index do |text, j|
              para = definition_paragraph(item, text, j)
              append(dd, "p",
                     paragraph(para, "#{path}/#{i}/#{j}", authored: false))
            end
            block(dd, item.nested, "#{path}/#{i}/nested") if item.nested
            Array(item.attached_children).each_with_index do |child, j|
              block(dd, child, "#{path}/#{i}/attached/#{j}")
            end
            append(list, "dd", dd)
          end
          append(parent, "dl", list)
        end

        # A definition term is AsciiDoc inline content. The parsed term
        # children the source front end supplies carry the inline markup
        # (nested emphasis, formatted text); the flattened term string,
        # parsed again, is the fallback.
        def definition_term_element(term, item, path, children: [])
          dt = C::Lists::DtElement.new
          if @in_definitions
            dt.id = "_#{Metanorma::Utils.random_uuid}"
            dt.anchor = unique_anchor("symbol", term)
          end
          children = parsed_term_children(term) if children.empty?
          if children.empty?
            append(dt, "#text", smart_text(term.to_s))
          else
            inline_content(dt, item, path, children: children)
          end
          dt
        end

        def parsed_term_children(term)
          core = ::Metanorma::Document::Builder::Source.parse(
            term.to_s, format: :asciidoc
          )
          para = Array(core.children).find do |child|
            child.is_a?(CORE::ParagraphBlock)
          end
          para ? Array(para.children) : []
        end

        def list_block(parent, node, path)
          list = super
          if list.is_a?(C::Lists::OrderedList)
            style = node.attr("style").to_s.downcase
            type = ORDERED_LIST_TYPES[style]
            list.type = type if type
            list.type ||= "arabic"
            start = node.attr("start").to_s
            list.start = start unless start.empty?
          end
          (@list_depths ||= {}.compare_by_identity)[list] =
            list_marker_depth(node)
          (@list_last_lines ||= {}.compare_by_identity)[list] =
            Array(node.items).last&.source_line
          list
        end

        # The legacy list omits an empty class attribute on an ordered list
        # whose source carries no role.
        def apply_list_attributes(list, node)
          super
          if list.is_a?(C::Lists::OrderedList) &&
             list.class_attr.to_s.empty?
            list.class_attr = nil
          end
          list
        end

        # The source front end leaves a nested list separated from its
        # parent item by a blank line (`*` item, then `**` items) as a
        # sibling list block; the item markers carry the nesting level, so
        # the deeper list is attached to the last item of the preceding
        # list, as the legacy parser nests it.
        def list_marker_depth(node)
          marker = Array(node.items).first&.marker.to_s
          match = /\A([*.\-])\1*/.match(marker)
          match ? match[0].length : 1
        end

        def nested_list_target(parent, node)
          depth = list_marker_depth(node)
          return nil if depth <= 1

          _name, previous = ordered_elements(parent).last
          return nil unless previous.is_a?(C::Lists::UnorderedList)

          list = trailing_list(previous)
          return nil if separate_styled_list?(list, node)

          depths = @list_depths ||= {}.compare_by_identity
          return nil unless depths[list].to_i == depth - 1

          Array(list.listitem).last
        end

        # A deeper-marker list introduced by its own block attribute list
        # after a blank line starts a new sibling list, as the legacy
        # parser breaks the nesting there.
        def separate_styled_list?(previous, child)
          return false if Array(child.element_attributes).empty?

          line = (@list_last_lines ||= {}.compare_by_identity)[previous]
          child_line = child.source_line
          return false unless line && child_line

          child_line.to_i > line.to_i + 1
        end

        def trailing_list(list)
          current = list
          loop do
            item = Array(current.listitem).last
            break unless item

            nested = (Array(item.unordered_lists) +
                      Array(item.ordered_lists)).last
            break unless nested

            current = nested
          end
          current
        end

        # Consecutive top-level lists of the same kind are one AsciiDoc list
        # even when a nested list or a blank line splits them in the source
        # front end's model; their items join the preceding list.
        def mergeable_list(parent, node)
          return nil unless %w[unordered ordered].include?(node.marker_type)
          return nil unless list_marker_depth(node) == 1
          return nil unless node.id.to_s.empty? && node.title.to_s.empty?
          return nil unless node.attr("style").to_s.empty?
          return nil unless node.attr("start").to_s.empty?
          return nil unless node.attr("role").to_s.empty?

          _name, previous = ordered_elements(parent).last
          return nil unless previous

          depths = @list_depths ||= {}.compare_by_identity
          return nil unless depths[previous] == 1

          ordered = node.marker_type == "ordered"
          expected = ordered ? C::Lists::OrderedList : C::Lists::UnorderedList
          previous.is_a?(expected) ? previous : nil
        end

        def merge_list_block(list, node, path)
          Array(node.items).each_with_index do |item, i|
            at = "#{path}/items/#{i}"
            li = C::Lists::ListItem.new
            if item.id && !item.id.to_s.empty?
              li.id = "_#{Metanorma::Utils.random_uuid}"
              li.anchor = item.id
            end
            inlines, blocks = Array(item.children).partition do |child|
              inline_child?(child)
            end
            unless inlines.empty?
              append(li, "p",
                     paragraph(item, "#{at}/p", authored: false,
                                                children: inlines))
            end
            blocks.each_with_index do |child, j|
              block(li, child, "#{at}/blocks/#{j}")
            end
            block(li, item.nested_list, "#{at}/nested") if item.nested_list
            append(list, "li", li)
          end
          list
        end

        def variant_title_paragraph?(node)
          role = node.attr("role").to_s
          style = node.attr("style").to_s
          (role.split(/[\s,]/) + style.split(/[\s,]/))
            .any? { |token| token.sub(/\A\./, "") == "variant-title" }
        end

        def variant_title_element(node, path)
          element = C::Inline::VariantTitleElement.new(id: id(node, path))
          type = node.attr("type").to_s
          element.type = type unless type.empty?
          inline_content(element, node, path)
          element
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
          subsequence = node.attr("subsequence").to_s
          formula.subsequence = subsequence unless subsequence.empty?
          append(parent, "formula", formula)
        end

        def append_table_cell(tr, row, cell, path, header: false, column: nil)
          style = table_cell_style(cell, column)
          header ||= cell.header || style == "h"
          klass = header ? C::Tables::HeaderTableCell : C::Tables::TextTableCell
          td = klass.new(id: id(cell, path), colspan: cell.colspan,
                         rowspan: cell.rowspan,
                         align: cell.alignment || column_alignment(column) ||
                           "left",
                         valign: cell.vertical_alignment || "top")
          if ASCII_DOC_CELL_STYLES.include?(style)
            asciidoc_cell(td, cell, path)
          else
            with_asciidoc_replacements { inline_content(td, cell, path) }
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
          children = Array(cell.children)
          if children.any? { |child| !inline_child?(child) }
            with_asciidoc_replacements do
              append_cell_block_children(td, cell, children, path)
            end
            return
          end

          source = cell.content.to_s
          if source.strip.empty?
            append(td, "p", paragraph(cell, "#{path}/p"))
            return
          end

          if (definition = cell_definition_list(children))
            block(td, definition, "#{path}/dl")
            return
          end

          if block_asciidoc_cell?(cell, source)
            core = ::Metanorma::Document::Builder::Source.parse(
              "#{source}\n", format: :asciidoc,
              base_dir: @node&.attr("docdir"), resolve_includes: false,
            )
            append_cell_block_children(td, cell, Array(core.children), path)
          else
            # The AsciiDoc style cell's inline content is one paragraph, as
            # the legacy front end renders it.
            with_asciidoc_replacements do
              append(td, "p",
                     paragraph(cell, "#{path}/p", authored: false,
                                                     children: children))
            end
          end
        end

        # Attach a cell's block children, wrapping consecutive inline runs
        # in their paragraph. A cell whose content the CoreModel already
        # parsed into blocks (a definition list, for instance) arrives with
        # typed block nodes rather than inline runs.
        def append_cell_block_children(td, cell, children, path)
          run = []
          children.each_with_index do |child, index|
            if inline_child?(child)
              run << child
            else
              unless run.empty?
                append(td, "p",
                       paragraph(cell, "#{path}/p#{index}", authored: false,
                                                              children: run))
                run = []
              end
              block(td, child, "#{path}/#{index}")
            end
          end
          return if run.empty?

          append(td, "p",
                 paragraph(cell, "#{path}/p", authored: false, children: run))
        end

        # A single-line definition list in an AsciiDoc cell (`Term ::
        # Definition`): the cell's inline children carry the term's and
        # definition's own inline markup, so split them at the separator
        # rather than reparsing the flattened cell text.
        DEFINITION_SEPARATOR = /(?<!:)::(?![:\w])/.freeze

        def cell_definition_list(children)
          return nil if children.empty?
          return nil unless children.all? { |child| inline_child?(child) }

          index = nil
          match = nil
          children.each_with_index do |child, i|
            next unless child.is_a?(CORE::TextContent)

            m = DEFINITION_SEPARATOR.match(child.text.to_s)
            next unless m

            index = i
            match = m
            break
          end
          return nil unless index

          text = children[index].text.to_s
          before = text[0...match.begin(0)].sub(/[ \t]+\z/, "")
          after = text[match.end(0)..].to_s.sub(/\A[ \t]+/, "")
          term_children = children[0...index].dup
          term_children << CORE::TextContent.new(text: before) unless before.empty?
          definition_children = []
          definition_children << CORE::TextContent.new(text: after) unless after.empty?
          definition_children.concat(children[(index + 1)..].to_a)
          return nil if definition_children.empty?

          term_text = ::Ceradoc::CoreModel::InlineContent
            .text_of(term_children).to_s.strip
          return nil if term_text.empty?

          item = CORE::DefinitionItem.new(
            term: term_text,
            terms: [term_text],
            term_children: term_children,
            definition_children: definition_children,
          )
          CORE::DefinitionList.new(items: [item])
        end

        # An AsciiDoc table cell holding block content (an image macro,
        # blocks with an attribute list, a delimiter, a list): the Ceradoc
        # CoreModel keeps only the cell's text, so the cell's source is
        # parsed through the source front end. A cell of inline content
        # carries its inline children (formatted text, hard line breaks).
        BLOCK_ASCIIDOC_CELL = /
          (?: \A | \n ) [ \t]* (?:
            \[ [^\]]* \] [ \t]* (?=\n|\z) |
            image:: | include:: |
            ([-=.*_+~\/])\1{3,} [ \t]* (?=\n|\z) |
            \.[ \t]+\S | \.\.+[ \t]+\S | \*+[ \t]+\S | -[ \t]+\S |
            [^\n:][^\n]*?::(?:[ \t]+[^\n]*)?[ \t]*(?=\n|\z)
          )
        /x.freeze

        def block_asciidoc_cell?(cell, source)
          children = Array(cell.children)
          return false if children.any? { |child| !inline_child?(child) }

          BLOCK_ASCIIDOC_CELL.match?(source)
        end
      end
    end
  end
end
