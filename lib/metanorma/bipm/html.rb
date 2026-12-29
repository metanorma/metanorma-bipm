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

        # The BIPM cover title in native order: main title in the document
        # language, main title in the other language, then the provenance
        # title ("GUM 1995 with minor corrections").
        def extract_display_title(bibdata)
          title = bipm_cover_title_items(bibdata,
                                         bipm_primary_lang(bibdata)).first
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
           bipm_text_html("coverpage-stage", basics[:type_line]),
           (bipm_text_html("coverpage-maturity", stage) if stage)]
            .compact.join
        end

        def bipm_cover_authors_html(bibdata)
          authors = bipm_cover_authors(bibdata)
          return if authors.empty?

          bipm_text_html("coverpage-tc-name", "#{authors.join(', ')}.")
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

          spans = runs.map { |run| bipm_element("span", "", escape_html(run)) }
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

        # docnumber ":" docyear "(draft revdate)" and the "Date:" line.
        def bipm_doc_number_html(bibdata, year)
          docnumber = bipm_primary_docnumber(bibdata)
          revdate = bipm_revdate(bibdata)
          draft_label = bipm_label("draft_label")
          draftinfo = revdate ? " (#{draft_label} #{revdate})" : ""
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
        # renderable HTML: the Relaton Title content as ordered inline
        # runs, with inline stems kept as their markup.
        def bipm_typed_title_html(bibdata, lang, type_suffix)
          titles = Array(safe_attr(bibdata, :title))
          item = titles.find do |t|
            safe_attr(t, :language) == lang &&
              safe_attr(t, :type).to_s == "title-#{type_suffix}"
          end
          item ? bipm_title_content_html(item) : ""
        end

        # The isodoc BIPM titlepage embeds the bibdata title XML
        # verbatim, so a title stem prints its markup. The Relaton Title
        # stores the content as a sanitised markup string; walk its
        # ordered inline content and escape the text runs.
        def bipm_title_content_html(item)
          content = item.inline_content if item.respond_to?(:inline_content)
          return escape_html(bipm_title_text(item).to_s) unless content

          content.nodes.filter_map { |node| bipm_title_node_html(node) }
            .join.strip
        end

        def bipm_title_node_html(node)
          return escape_html(node) if node.is_a?(String)
          return nil unless node.respond_to?(:content)

          node.content
        end

        def bipm_cover_title_items(bibdata, lang)
          items = Array(safe_attr(bibdata, :title))
          other = lang == "fr" ? "en" : "fr"
          [bipm_main_title(items, lang), bipm_main_title(items, other),
           bipm_provenance_title(items, lang)].compact.reject(&:empty?)
        end

        def bipm_main_title(items, lang)
          item = items.find do |t|
            safe_attr(t, :language) == lang &&
              %w[title-main main].include?(safe_attr(t, :type).to_s)
          end || items.find do |t|
            safe_attr(t, :language) == lang &&
              safe_attr(t, :type).to_s.empty?
          end
          bipm_title_text(item)
        end

        def bipm_provenance_title(items, lang)
          item = items.find do |t|
            safe_attr(t, :language) == lang &&
              safe_attr(t, :type).to_s == "title-provenance"
          end
          bipm_title_text(item)
        end

        def bipm_title_text(item)
          item && extract_text_value(item).to_s.strip
        end

        def bipm_primary_docnumber(bibdata)
          ids = Array(safe_attr(bibdata, :docidentifier))
          primary = ids.find { |di| safe_attr(di, :primary).to_s == "true" } ||
            ids.first
          safe_attr(primary, :content).to_s.strip
        end

        # The BIPM draft date is the bare <version> text; it doubles as
        # the revdate of the "Date:" line.
        def bipm_revdate(bibdata)
          version = Array(safe_attr(bibdata, :version)).first
          content = safe_attr(version, :content).to_s.strip
          content.empty? ? nil : content
        end

        def bipm_docyear(bibdata)
          copyright = Array(safe_attr(bibdata, :copyright)).first
          from = safe_attr(copyright, :from)
          year = from.is_a?(String) ? from : safe_attr(from, :content).to_s
          year = safe_attr(from, :text).to_s if year.empty?
          year.to_s[/\d{4}/]
        end

        def bipm_org_abbrev(bibdata)
          acronym = bipm_committee_ident(bipm_committee(bibdata))
          acronym.empty? ? "BIPM" : acronym
        end

        # The committee contributor (role author, description committee)
        # carries the Committee subdivision with its identifiers and
        # localized names.
        def bipm_committee(bibdata)
          contributor = Array(safe_attr(bibdata, :contributor)).find do |c|
            Array(safe_attr(c, :role)).any? do |role|
              bipm_committee_role?(role)
            end
          end
          org = contributor && safe_attr(contributor, :organization)
          Array(safe_attr(org, :subdivision)).find do |sub|
            safe_attr(sub, :type).to_s == "Committee"
          end
        end

        def bipm_committee_role?(role)
          return false unless safe_attr(role, :type).to_s == "author"

          Array(safe_attr(role, :description)).any? do |d|
            extract_text_value(d).to_s.strip == "committee"
          end
        end

        def bipm_committee_ident(committee)
          ids = Array(safe_attr(committee, :identifier))
          ident = ids.find { |i| safe_attr(i, :type).to_s != "full" } ||
            ids.first
          safe_attr(ident, :content).to_s.strip
        end

        def bipm_committee_line(bibdata, lang)
          committee = bipm_committee(bibdata)
          return nil unless committee

          acronym = bipm_committee_ident(committee)
          name = bipm_committee_name(committee, lang)
          line = [acronym, name].reject(&:empty?).join(": ")
          line.empty? ? nil : line
        end

        def bipm_committee_name(committee, lang)
          names = Array(safe_attr(committee, :name))
          entry = names.find { |n| safe_attr(n, :language) == lang } ||
            names.first
          entry ? extract_text_value(entry).to_s.strip : ""
        end

        # The author roster of the native coverpage-tc-name block:
        # "Name (Affiliation), Name (Affiliation), ..." — authors and
        # editors carrying a person name.
        def bipm_cover_authors(bibdata)
          Array(safe_attr(bibdata, :contributor))
            .filter_map { |c| bipm_cover_author(c) }
        end

        def bipm_author_role?(contributor)
          Array(safe_attr(contributor, :role)).any? do |role|
            %w(author editor).include?(safe_attr(role, :type).to_s)
          end
        end

        def bipm_cover_author(contributor)
          return unless bipm_author_role?(contributor)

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
          name = org ? bipm_org_name(org) : ""
          parts = [name, bipm_org_location(org)].reject(&:empty?)
          parts.empty? ? nil : parts.join(", ")
        end

        def bipm_org_name(org)
          names = Array(safe_attr(org, :name))
          entry = names.find { |n| safe_attr(n, :language) == language } ||
            names.first
          entry ? extract_text_value(entry).to_s.strip : ""
        end

        def bipm_org_location(org)
          address = Array(safe_attr(org, :address)).first
          extract_text_value(safe_attr(address, :formatted_address)).to_s.strip
        end

        def bipm_stage_display(bibdata)
          stage = Array(safe_attr(safe_attr(bibdata, :status), :stage)).first
          value = safe_attr(stage, :content).to_s.strip
          return nil if value.empty?

          # isodoc prints the stage through the flavor stage_dict
          # ("in-force" becomes "En Vigeur" on French covers), not the
          # raw bibdata value.
          localized = bipm_gem_labels.dig("stage_dict", value) || value
          bipm_status_print(localized)
        end

        def bipm_doctype_display(bibdata)
          ext = safe_attr(bibdata, :ext)
          doctype = safe_attr(ext, :doctype)
          value = safe_attr(doctype, :content).to_s.strip
          value = safe_attr(doctype, :abbreviation).to_s.strip if value.empty?
          return nil if value.empty?

          bipm_status_print(value)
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
