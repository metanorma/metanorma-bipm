# frozen_string_literal: true

require "metanorma/html"
require "yaml"

module Metanorma
  module Bipm
    # HTML format adapter slice for the BIPM flavor: binds the flavor's
    # document root to the standard document rendering.
    module Html
      class Renderer < Metanorma::Html::StandardRenderer
        register_render "Metanorma::Bipm::Document::Root",
                        :render_standard_document

        I18N_DIR = File.expand_path("../../isodoc/bipm", __dir__)

        # isodoc's BIPM i18n labels layered over the isodoc defaults.
        BIPM_LABELS = {
          "en" => { "date" => "Date", "draft_label" => "draft" },
          "fr" => { "date" => "Date", "draft_label" => "brouillon" },
        }.freeze

        # The BIPM/JCGM native titlepage (isodoc bipm) carries the full
        # cover identity: the stage/type bands, the docnumber line with
        # its draft date, the bilingual cover title, the publisher line,
        # the committee line and the author roster. Render the same text
        # in the same order from the parsed bibdata.
        def render_coverpage(doc)
          bibdata = doc.bibdata
          return super unless bibdata

          bipm_element("div", %( class="title-section"),
                       bipm_cover_furniture(bibdata)) +
            bipm_element("hr", %( class="cover-separator"), "")
        end

        # The BIPM bibdata carries its titles in the ISO TitleCollection
        # vocabulary; the base extraction only reads a bare +title+.
        def extract_display_title(bibdata)
          title = bipm_title_text(
            bipm_cover_title_items(bibdata, bipm_primary_lang(bibdata)).first,
          )
          return title if title && !title.empty?

          super
        end

        BIPM_ANCILLARY_TITLES = {
          part: ["level4_ancillary", "part"],
          appendix: ["level2_ancillary", "appendix"],
          annexid: ["level3_ancillary", "annex"],
        }.freeze

        private

        def bipm_cover_furniture(bibdata)
          lang = bipm_primary_lang(bibdata)
          basics = { year: bipm_docyear(bibdata),
                     stage: bipm_stage_display(bibdata),
                     type_line: bipm_type_line(bibdata) }
          runs = bipm_cover_title_items(bibdata, lang)
            .map { |item| bipm_cover_run_html(item) }
          bipm_cover_top(bibdata, runs, basics) +
            bipm_cover_bottom(bibdata, lang, basics)
        end

        def bipm_type_line(bibdata)
          org = bipm_org_abbrev(bibdata)
          doctype = bipm_doctype_display(bibdata)
          "#{org} #{doctype}".strip
        end

        def bipm_cover_top(bibdata, runs, basics)
          [bipm_cover_title_html(runs, "cover-title"),
           bipm_ancillary_title_stack(bibdata),
           bipm_band_html("document-stage-band", "document-stage",
                          basics[:stage]),
           bipm_band_html("document-type-band", "document-type",
                          basics[:type_line]),
           bipm_doc_number_html(bibdata, basics[:year]),
           bipm_cover_logos_html,
           bipm_cover_title_html(runs, "cover-title cover-title-sub")].join
        end

        def bipm_cover_bottom(bibdata, lang, basics)
          committee = bipm_committee_line(bibdata, lang)
          stage = basics[:stage]
          logo = "Bureau International de Poids et Mesures #{basics[:year]}"
          [bipm_text_html("coverpage-logo", logo.strip),
           (bipm_text_html("coverpage-tc-name", committee) if committee),
           bipm_cover_authors_html(bibdata),
           bipm_cover_authorizers_html(bibdata),
           bipm_text_html("coverpage-stage", basics[:type_line]),
           (bipm_text_html("coverpage-maturity", stage) if stage)]
            .compact.join
        end

        def bipm_cover_authors_html(bibdata)
          authors = bipm_cover_authors(bibdata)
          return if authors.empty?

          bipm_text_html("coverpage-tc-name", "#{authors.join(', ')}.")
        end

        def bipm_cover_authorizers_html(bibdata)
          names = bipm_contributors(bibdata, "authorizer").filter_map do |c|
            org = safe_attr(c, :organization)
            bipm_authorizer_name(Array(safe_attr(org, :name)), language)
          end
          return if names.empty?

          label = bipm_gem_labels["authorized"]
          bipm_text_html("coverpage-tc-name", "#{label}: #{names.join(', ')}")
        end

        def bipm_authorizer_name(names, lang)
          fallback = nil
          names.flat_map { |name| bipm_name_variants(name) }.each do |name|
            text = extract_text_value(name).to_s.strip
            next if text.empty?
            return text if name.language == lang

            fallback ||= text
          end
          fallback
        end

        # LocalizedName maps only direct text. Lutaml retains nested
        # variants in the complement, with the same language and text fields.
        def bipm_name_variants(name)
          entries = name.complement&.unknown_child_entries
          variants = Array(entries).filter_map do |entry|
            name.class.from_xml(entry.raw) if entry.name == "variant"
          end
          [name, *variants]
        end

        def bipm_element(tag, extra_attrs, content)
          render_liquid("_element.html.liquid", {
                          "tag" => tag,
                          "extra_attrs" => extra_attrs,
                          "content" => content,
                        })
        end

        # The theme's cover slot renders the publisher mark(s). No mark
        # declared (or no usable publisher logo) yields no wrapper.
        def bipm_cover_logos_html
          logos = publisher_logo_spans(slot: "cover", height: 48,
                                       span_class: "cover-logo")
          return "" if logos.empty?

          render_liquid("_element.html.liquid", {
                          "tag" => "div",
                          "extra_attrs" => %( class="cover-publishers"),
                          "content" => logos.join("\n"),
                        })
        end

        def bipm_cover_title_html(runs, css_class)
          return "" if runs.empty?

          spans = runs.map { |run| bipm_element("span", "", run) }
          bipm_element("div", %( class="#{css_class}"), spans.join(" "))
        end

        def bipm_band_html(css_class, text_class, text)
          return "" unless text

          inner = bipm_element("p", %( class="#{text_class}"),
                               escape_html(text))
          bipm_element("div", %( class="#{css_class}"), inner)
        end

        def bipm_text_html(css_class, text)
          bipm_element("div", %( class="#{css_class}"), escape_html(text))
        end

        def bipm_doc_number_html(bibdata, year)
          docnumber = bipm_primary_docnumber(bibdata)
          revdate = bipm_revdate(bibdata)
          draftinfo = bipm_draft_info(bibdata, revdate)
          line = "#{docnumber} : #{year}#{draftinfo}".strip
          date_line = "#{bipm_label('date')}: #{revdate}" if revdate
          bipm_text_html("doc-number", line) +
            (date_line ? bipm_text_html("doc-revdate", date_line) : "")
        end

        # Cover title runs in native order: main title in the document
        # language, main title in the other language, then the
        # provenance title ("GUM 1995 with minor corrections").
        # The bilingual ancillary-title stack of the isodoc BIPM titlepage
        # (title-first / title-second spans): "Part 1: ...", "Annex 2: ...",
        # "Appendix 1: ..." lines, labelled from the flavor i18n level
        # ancillary labels with the structured-identifier numbers.
        def bipm_ancillary_title_stack(bibdata)
          ext = safe_attr(bibdata, :ext)
          sid = safe_attr(ext, :structuredidentifier)
          return "" unless sid

          runs = bipm_ancillary_runs(bibdata, sid)
          return "" if runs.empty?

          spans = runs.map do |css, line|
            bipm_element("span", %( class="#{css}"), line)
          end
          bipm_element("div", "", spans.join("<br/>"))
        end

        def bipm_ancillary_runs(bibdata, sid)
          lang = bipm_primary_lang(bibdata)
          BIPM_ANCILLARY_TITLES.flat_map do |id_key, (label_key, type_suffix)|
            number = safe_attr(sid, id_key).to_s.strip
            next [] if number.empty?

            bipm_ancillary_lines(bibdata, lang, [label_key, type_suffix],
                                 number)
          end
        end

        def bipm_ancillary_lines(bibdata, lang, label_spec, number)
          label_key, type_suffix = label_spec
          other = lang == "fr" ? "en" : "fr"
          specs = [[lang, label_key, "title-first"],
                   [other, "#{label_key}_alt", "title-second"]]
          specs.filter_map do |l, key, css|
            label = bipm_gem_labels[key] or next
            content = bipm_typed_title_html(bibdata, l, type_suffix)
            prefix = "#{escape_html(label)} #{escape_html(number)}:"
            [css, content.empty? ? prefix : "#{prefix} #{content}"]
          end
        end

        # The bibdata title text for a language and one of the ancillary
        # title types (title-part / title-appendix / title-annex), as
        # renderable HTML: text runs in source order with inline stems
        # rendered as both their MathML and their AsciiMath source.
        def bipm_typed_title_html(bibdata, lang, type_suffix)
          titles = safe_attr(bibdata, :titles)
          return "" unless titles.respond_to?(:items)

          item = titles.items.find do |t|
            t.language == lang && t._type.to_s == "title-#{type_suffix}"
          end
          item ? bipm_title_content_html(item) : ""
        end

        # The isodoc BIPM titlepage embeds the bibdata title XML
        # verbatim, so a title stem prints both linearizations: the
        # MathML text and the literal AsciiMath source ("f ~~ 1121
        # "unitsml(THz)""). Walk element_order to keep the stem between
        # its surrounding text runs.
        def bipm_title_content_html(item)
          order = item.element_order if item.respond_to?(:element_order)
          return escape_html(bipm_title_text(item)) unless order.is_a?(Array)

          stems = Array(item.stem).dup
          order.filter_map { |el| bipm_title_element_html(el, stems) }
            .join.strip
        end

        def bipm_title_element_html(elem, stems)
          return unless elem.is_a?(Lutaml::Xml::Element)
          return elem.text_content.to_s if elem.text?
          return unless elem.name == "stem"

          stem = stems.shift
          stem ? bipm_title_stem_html(stem) : nil
        end

        def bipm_title_stem_html(stem)
          parts = Array(stem.math).filter_map do |m|
            m.to_xml if m.respond_to?(:to_xml)
          end
          source = bipm_stem_source(stem)
          parts << escape_html(source) unless source.empty?
          parts.join
        end

        def bipm_stem_source(stem)
          Array(stem.asciimath).filter_map do |a|
            a.is_a?(String) ? a : a.text
          end.join
        end

        def bipm_cover_title_items(bibdata, lang)
          titles = safe_attr(bibdata, :titles)
          return [] unless titles.respond_to?(:items)

          items = titles.items
          other = lang == "fr" ? "en" : "fr"
          [bipm_main_title(items, lang), bipm_main_title(items, other),
           bipm_provenance_title(items, lang)].compact
            .reject { |item| bipm_title_text(item).empty? }
        end

        def bipm_main_title(items, lang)
          items.find do |t|
            t.language == lang && %w[title-main main].include?(t._type.to_s)
          end || items.find { |t| t.language == lang && t._type.to_s.empty? }
        end

        def bipm_provenance_title(items, lang)
          items.find do |t|
            t.language == lang && t._type.to_s == "title-provenance"
          end
        end

        def bipm_title_text(item)
          item && extract_plain_text(item)
        end

        # A formula is shown as such; plain text would lose it.
        def bipm_cover_run_html(item)
          return render_mixed_inline(item) if Array(item.stem).any?

          escape_html(bipm_title_text(item))
        end

        def bipm_primary_docnumber(bibdata)
          ids = Array(safe_attr(bibdata, :doc_identifier))
          primary = ids.find { |di| safe_attr(di, :primary).to_s == "true" } ||
            ids.first
          Array(safe_attr(primary, :value)).join.strip
        end

        # :revdate: becomes an updated date, even when :draft: supplies
        # a separate version such as v3.01.
        def bipm_revdate(bibdata)
          updated = Array(safe_attr(bibdata, :date)).find do |date|
            safe_attr(date, :type) == "updated"
          end
          cover_date_text(safe_attr(updated, :on))
        end

        # Without a draft the converter repeats the date in <version>.
        def bipm_draft_info(bibdata, revdate)
          draft = safe_attr(safe_attr(bibdata, :version), :content).to_s.strip
          return "" if draft.empty?

          details = [draft, revdate].compact.uniq.join(", ")
          " (#{bipm_label('draft_label')} #{details})"
        end

        def bipm_docyear(bibdata)
          copyright = Array(safe_attr(bibdata, :copyright)).first
          from = safe_attr(copyright, :from)
          # The Relaton DateTime wrapper keeps the element text as
          # content (with an optional @text mirror).
          year = safe_attr(from, :content).to_s
          year = safe_attr(from, :text).to_s if year.empty?
          year[/\d{4}/]
        end

        def bipm_org_abbrev(bibdata)
          committee = bipm_committee(bibdata)
          acronym = safe_attr(committee, :acronym).to_s.strip
          acronym.empty? ? "BIPM" : acronym
        end

        def bipm_committee(bibdata)
          ext = safe_attr(bibdata, :ext)
          group = safe_attr(ext, :editorial_group)
          Array(safe_attr(group, :committee)).first
        end

        def bipm_committee_line(bibdata, lang)
          committee = bipm_committee(bibdata)
          return nil unless committee

          acronym = safe_attr(committee, :acronym).to_s.strip
          name = bipm_committee_name(committee, lang)
          line = [acronym, name].reject(&:empty?).join(": ")
          line.empty? ? nil : line
        end

        def bipm_committee_name(committee, lang)
          variant = Array(safe_attr(committee, :variant)).find do |v|
            safe_attr(v, :language) == lang
          end
          variant ? extract_text_value(variant).to_s.strip : ""
        end

        # The author roster of the native coverpage-tc-name block:
        # "Name (Affiliation), Name (Affiliation), ..." — authors and
        # editors carrying a person name.
        def bipm_cover_authors(bibdata)
          bipm_contributors(bibdata, "author", "editor")
            .filter_map { |c| bipm_cover_author(c) }
        end

        def bipm_contributors(bibdata, *types)
          Array(safe_attr(bibdata, :contributor)).select do |contributor|
            Array(safe_attr(contributor, :role)).any? do |role|
              types.include?(safe_attr(role, :type).to_s)
            end
          end
        end

        def bipm_cover_author(contributor)
          person = safe_attr(contributor, :person) or return
          name = extract_text_value(
            safe_attr(safe_attr(person, :name), :completename),
          ).to_s.strip
          return if name.empty?

          affiliation = bipm_person_affiliation(person)
          affiliation.empty? ? name : "#{name} (#{affiliation})"
        end

        # isodoc's extract_person_affiliations: the organization name
        # followed by its formatted address, comma-joined.
        def bipm_person_affiliation(person)
          Array(safe_attr(person, :affiliation))
            .filter_map { |aff| bipm_affiliation_text(aff) }.first.to_s
        end

        def bipm_affiliation_text(aff)
          org = safe_attr(aff, :organization)
          name = org ? extract_text_value(safe_attr(org, :name)).to_s.strip : ""
          parts = [name, bipm_org_location(org)].reject(&:empty?)
          parts.empty? ? nil : parts.join(", ")
        end

        def bipm_org_location(org)
          address = Array(safe_attr(org, :address)).first
          location = extract_text_value(
            safe_attr(address, :formatted_address),
          ).to_s.strip
          return location unless location.empty?

          safe_attr(address, :formatted_address_attr).to_s.strip
        end

        def bipm_stage_display(bibdata)
          stage = Array(safe_attr(safe_attr(bibdata, :status), :stage)).first
          value = Array(safe_attr(stage, :value)).join.strip
          return nil if value.empty?

          # isodoc prints the stage through the flavor stage_dict
          # ("in-force" becomes "En Vigeur" on French covers), not the
          # raw bibdata value.
          localized = bipm_gem_labels.dig("stage_dict", value) || value
          bipm_status_print(localized)
        end

        def bipm_doctype_display(bibdata)
          ext = safe_attr(bibdata, :ext)
          doctypes = safe_attr(ext, :doctype_element)
          return nil if Array(doctypes).empty?

          value = Array(safe_attr(Array(doctypes).first, :value)).join.strip
          value.empty? ? nil : bipm_status_print(value)
        end

        # isodoc BIPM status_print: capitalize words but keep en/de
        # particles lowercase after the first ("Mise en Pratique");
        # "cipm-mra" and "procès-verbal" stay as printed.
        def bipm_status_print(status)
          return "Procès-Verbal" if status == "procès-verbal"
          return "CIPM-MRA" if status == "cipm-mra"

          status.split(/[- ]/).map.with_index do |word, i|
            if %w(en de).include?(word) && i.positive?
              word
            else
              word.capitalize
            end
          end.join(" ")
        end

        def bipm_primary_lang(_bibdata)
          %w[en fr].include?(language) ? language : "en"
        end

        def bipm_label(key)
          labels = BIPM_LABELS[language] || BIPM_LABELS["en"]
          gem_labels = bipm_gem_labels[language] || {}
          gem_labels[key.to_s] || labels[key.to_s]
        end

        def bipm_gem_labels
          @bipm_gem_labels ||= begin
            path = File.join(I18N_DIR, "i18n-#{language}.yaml")
            path = File.join(I18N_DIR, "i18n-en.yaml") unless File.exist?(path)
            YAML.safe_load_file(path) || {}
          rescue StandardError
            {}
          end
        end
      end
    end
  end
end
