# frozen_string_literal: true

module Metanorma
  module Bipm
    module Document
      class Builder
        # The BIPM preface and terms partition (legacy Standoc section
        # dispatch): the preamble blocks before the first section become the
        # foreword, the preface-titled sections are collected in the preface
        # while the document is still in its preface, and the terms section
        # is the terms element.
        module Preface
          S = ::Metanorma::Standoc::Document::Sections
          C = ::Metanorma::Document::Components
          CORE = ::Ceradoc::CoreModel

          # The section titles Standoc streamlines to a canonical type.
          SECTIONTYPE_STREAMLINE = {
            "terms and definitions" => [
              "terms, definitions, symbols and abbreviated terms",
              "terms, definitions, symbols and abbreviations",
              "terms, definitions and symbols",
              "terms, definitions and abbreviations",
              "terms, definitions and abbreviated terms",
              "terms and definitions",
            ],
            "symbols and abbreviated terms" => [
              "symbols and abbreviated terms", "symbols",
              "abbreviated terms", "abbreviations",
              "symbols and abbreviations",
            ],
            "acknowledgements" => %w[acknowledgements acknowledgments],
            "executivesummary" => [
              "executive summary", "executive-summary",
              "executive_summary",
            ],
          }.freeze

          PREFACE_CLAUSE_NAMES = %w[
            abstract foreword introduction metanorma-extension termdocsource
            acknowledgements executivesummary
          ].freeze

          MAIN_CLAUSE_NAMES = [
            "normative references", "terms and definitions", "scope",
            "symbols and abbreviated terms", "clause", "bibliography",
          ].freeze

          # The preface elements keyed by their section type. The abstract
          # element is produced by the `[abstract]` style alone (a section
          # merely titled Abstract is a plain clause).
          PREFACE_ELEMENTS = {
            "foreword" => :foreword,
            "acknowledgements" => :acknowledgements,
            "executivesummary" => :executivesummary,
          }.freeze

          private

          # ---- preamble -----------------------------------------------------

          # The blocks before the first section of the body; the document
          # title, comments, front matter and a bibliography block are not
          # preamble content.
          def preamble_blocks(body)
            leading = []
            body.each do |node|
              break if node.is_a?(CORE::SectionElement) ||
                (node.is_a?(CORE::HeaderElement) &&
                  !node.document_title?)

              next if comment?(node) || node.is_a?(CORE::Bibliography) ||
                node.is_a?(CORE::FrontmatterBlock) ||
                (node.is_a?(CORE::HeaderElement) &&
                  node.document_title?)

              leading << node
            end
            leading
          end

          # A preamble of review blocks only carries nothing the reader sees.
          def preamble_content?(leading)
            leading.any? { |node| !node.is_a?(CORE::ReviewerBlock) }
          end

          def add_foreword(nodes)
            @preamble_foreword = nodes
          end

          def build_preamble_foreword(nodes)
            foreword = S::Foreword.new(
              id: "_#{Metanorma::Utils.random_uuid}",
              obligation: "informative",
            )
            label = document_label("foreword") || "Foreword"
            foreword.title = preface_title_element(label)
            nodes.each_with_index do |node, index|
              next if comment?(node)

              block(foreword, node, "document/foreword/#{index}")
            end
            foreword
          end

          # The preface elements in the order the legacy preface cleanup
          # assembles them: abstract, foreword, preface clauses (document
          # order), acknowledgements, executivesummary.
          def add_preface(root)
            return if @preface_items.empty? && @preface_clauses.empty? &&
              @preamble_foreword.nil?

            root.preface ||= S::Preface.new
            if (node, path = @preface_items[:abstract])
              append(root.preface, "abstract",
                     build_preface_item(node, path, :abstract))
            end
            if @preamble_foreword
              append(root.preface, "foreword",
                     build_preamble_foreword(@preamble_foreword))
            elsif (node, path = @preface_items[:foreword])
              append(root.preface, "foreword",
                     build_preface_item(node, path, :foreword))
            end
            @preface_clauses.each do |node, path|
              root.preface.content ||= []
              append(root.preface, "clause", preface_section(node, path))
            end
            if (node, path = @preface_items[:acknowledgements])
              append(root.preface, "acknowledgements",
                     build_preface_item(node, path, :acknowledgements))
            end
            if (node, path = @preface_items[:executivesummary])
              append(root.preface, "executivesummary",
                     build_preface_item(node, path, :executivesummary))
            end
          end

          def preface_title_element(text, path = "title")
            element = C::Inline::TitleWithAnnotationElement.new(
              id: "_#{Metanorma::Utils.random_uuid}",
            )
            inline_markup_text(element, text.to_s, new_markup_state, path)
            element
          end

          # ---- top-level section classification -----------------------------

          def add_preface_section(root, node, path)
            type = node.is_a?(CORE::SectionElement) ? sectiontype(node) : nil
            kind = PREFACE_ELEMENTS[type]
            if kind
              add_preface_item(root, node, path, kind)
            else
              @preface_clauses << [node, path]
            end
          end

          def add_preface_item(_root, node, path, kind)
            @preface_items[kind] = [node, path]
          end

          def build_preface_item(node, path, kind)
            klass = case kind
                    when :abstract then S::Abstract
                    when :foreword then S::Foreword
                    when :acknowledgements then S::Acknowledgements
                    else S::ContentSection
                    end
            section = klass.new(id: "_#{Metanorma::Utils.random_uuid}")
            authored = attribute_value(node, "obligation").to_s
            if !authored.empty?
              section.obligation = authored
            elsif kind != :abstract
              section.obligation = "informative"
            end
            anchor = authored_anchor(node)
            section.anchor = anchor if anchor
            section.title = section_title(node)
            add_section_children(section, node, path, :preface)
            section
          end

          # The terms section: the terms element opens with the no-terms
          # boilerplate the legacy terms cleanup inserts, followed by the
          # section's content.
          def add_terms_section(root, node, path)
            terms = S::TermsSection.new(id: "_#{Metanorma::Utils.random_uuid}")
            authored = attribute_value(node, "obligation").to_s
            terms.obligation = authored.empty? ? "normative" : authored
            anchor = authored_anchor(node)
            terms.anchor = anchor if anchor
            terms.title = section_title(node)
            label = document_label("no_terms_boilerplate")
            if label && !label.empty?
              append(terms, "p",
                     paragraph(CORE::ParagraphBlock.new(content: label),
                               "#{path}/p", authored: false))
            end
            Array(node.children).each_with_index do |child, index|
              next if comment?(child)

              block(terms, child, "#{path}/#{index}")
            end
            append(root.sections, "terms", terms)
          end

          # ---- section typing (the legacy Standoc sectiontype) -------------

          def top_section_type(node)
            return nil unless node.is_a?(CORE::SectionElement)

            sectiontype(node)
          end

          def initialize_section_state
            @preface = true
            @sectiontype_seen = []
            @sectiontype_seen_canonical = []
          end

          # BIPM streamlines Introduction to a plain clause; the terms title
          # is returned before the preface filter runs.
          def sectiontype(node, level = true)
            ret = sectiontype1(node)
            return ret if ret == "terms and definitions"

            ret1 = preface_main_filter(sectiontype_streamline(ret), node)
            return ret1 if %w[symbols and abbreviated terms
                              metanorma-extension].include?(ret1)
            return nil unless !level || node.level.to_i <= 1 ||
              heading_attribute(node)

            return nil if heading_attribute(node).nil? &&
              @sectiontype_seen.include?(ret)

            @sectiontype_seen << ret unless ret1.nil?
            @sectiontype_seen_canonical << ret1 unless ret1.nil?
            ret1
          end

          def sectiontype1(node)
            return "abstract" if attribute_value(node, "style") == "abstract"

            heading = heading_attribute(node)
            return heading.to_s.downcase unless heading.nil?

            ::Metanorma::Document::ClauseTypes.default.normalize(
              substitute_attributes(node.title.to_s),
            )
          end

          def heading_attribute(node)
            value = attribute_value(node, "heading").to_s
            value.empty? ? nil : value
          end

          def sectiontype_streamline(ret)
            value = ret.to_s
            return "clause" if value == "introduction"

            SECTIONTYPE_STREAMLINE.each do |type, titles|
              return type if titles.include?(value)
            end
            value
          end

          def preface_main_filter(ret, node)
            return ret if node.level.to_i > 1

            start_main_section(ret, node)
            return nil if @preface && MAIN_CLAUSE_NAMES.include?(ret)
            return nil if !@preface && PREFACE_CLAUSE_NAMES.include?(ret)

            ret
          end

          def start_main_section(ret, node)
            return if section_style(node) == "preface"

            @preface = false if MAIN_CLAUSE_NAMES.include?(ret)
            if (PREFACE_CLAUSE_NAMES &
                (@sectiontype_seen_canonical + [ret])).empty?
              @preface = false
            end
          end
        end
      end
    end
  end
end
