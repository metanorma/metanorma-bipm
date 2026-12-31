module Metanorma
  module Bipm
    module Presentation
    # Logos and SI-aspect marks embedded into presentation XML live with
    # the flavor's assets, not in the deleted legacy HTML asset tree.
    ASSET_DIR = File.expand_path("../assets", __dir__).freeze

    class XMLConvert < Metanorma::Generic::PresentationXMLConvert
      # Core's svg_load resolves against @libdir/html; the flavor reads its
      # presentation assets from ASSET_DIR.
      def svg_load(directory, filename)
        path = File.join(ASSET_DIR, *directory, filename)
        File.exist?(path) or return
        File.read(path).sub('<?xml version="1.0" encoding="UTF-8"?>', "")
      end

      def bibdata_i18n(bibdata)
        super
        bibdata_id(bibdata)
        bibdata_dates(bibdata)
        bibdata_titles(bibdata)
        bibdata_depictions(bibdata)
        bibdata_logos(bibdata)
      end

      def bibdata_logos(bibdata)
        @bibm_logo_ids = []
        bibdata_logo_publisher(bibdata)
        bibdata_logo_committee(bibdata)
      end

      def bibdata_logo_publisher(bibdata)
        bipm = bibdata.at(ns("./contributor[role/@type = 'publisher']/" \
                             "organization[abbreviation = 'BIPM']")) or return
        logo_full = svg_load("logo", "bipm-logo_full.svg")
        logo_small = svg_load("logo", "bipm-logo_bipm.svg")
        @bibm_logo_ids ||= []
        [logo_full, logo_small].compact.each do |file|
          id = logo_svg_id(file)
          id and @bibm_logo_ids << id
        end
        bipm << <<~XML
          <logo type="full"><image src="" mimetype="image/svg+xml">#{logo_full}</image></logo>
          <logo type="small"><image src="" mimetype="image/svg+xml">#{logo_small}</image></logo>
        XML
      end

      def bibdata_logo_committee(bibdata)
        # A committee mark that repeats a publisher mark embeds the same
        # SVG (and its internal id) twice; skip it to keep document ids
        # unique (STANDOC_36).
        @bibm_logo_ids ||= []
        bibdata.xpath(ns("./contributor[role/@type = 'author']" \
                         "[role/description = 'committee']/organization/" \
                         "subdivision[@type = 'Committee']")).each do |com|
          com.xpath(ns("./identifier[not(@type = 'full')]")).each do |a|
            filename = "bipm-logo_#{a.text.downcase}.svg"
            file = svg_load("logo", filename) or next
            id = logo_svg_id(file)
            id and @bibm_logo_ids.include?(id) and next
            id and @bibm_logo_ids << id
            com << <<~XML
              <logo><image src="" mimetype="image/svg+xml">#{file}</image></logo>
            XML
          end
        end
      end

      def logo_svg_id(file)
        file.to_s[/<svg\b[^>]*\bid="([^"]+)"/, 1]
      end

      def bibdata_depictions(bibdata)
        s = bibdata.at(ns("./ext/si-aspect"))&.text or return
        ins = bibdata.at(ns("./ext"))
        name = "si-circle-constants_#{s}.svg"
        s.start_with?("units") and name = "si-circle-#{s}.svg"
        file = svg_load("si-aspect", name) or return
        ins.previous = <<~XML
          <depiction type='si-aspect'><image src="" mimetype="image/svg+xml">#{file}</image></depiction>
        XML
      end

      def bibdata_id(bibdata)
        id = bibdata
          .at(ns("./docidentifier[@type = 'BIPM-parent-document']")) or
          return
        parts = bibdata_id_parts(bibdata)
        id.next = bibdata_id1(@lang, id.dup, parts, false)
        id.next = bibdata_id1(@lang == "en" ? "fr" : "en", id.dup, parts, true)
      end

      def bibdata_id_parts(bibdata)
        %w(appendix annexid part subpart).map do |w|
          bibdata.at(ns("./ext/structuredidentifier/#{w}"))&.text
        end
      end

      def bibdata_id1(lang, id, parts, alt)
        id["type"] = "BIPM"
        id["language"] = lang
        m = []
        parts.each_with_index do |p, i|
          p.nil? and next
          lbl = @i18n.get["level#{i + 2}_ancillary#{'_alt' if alt}"]
          m << "#{lbl} #{p}"
        end
        id.children = "#{id.text} #{m.join(' ')}"
        id
      end

      def bibdata_dates(bibdata)
        pubdate = bibdata.at(ns("./date[not(@format)][@type = 'published']"))
        pubdate or return
        meta = metadata_init(@lang, @script, @locale, @i18n)
        pubdate.next = pubdate.dup
        pubdate.next["format"] = "ddMMMyyyy"
        pubdate.next.children = meta.monthyr(pubdate.text)
      end

      def bibdata_titles(bibdata)
        app = bibdata.at(ns("//bibdata/ext/structuredidentifier/part")) or
          return
        bibdata_part_titles(bibdata, app.text.sub(/\.\d+/, ""))
        bibdata_subpart_titles(bibdata, app.text.sub(/\d+\./, ""))
      end

      def bibdata_part_titles(bibdata, num)
        bibdata_numbered_titles(bibdata, num, "title-part", 4)
      end

      def bibdata_subpart_titles(bibdata, num)
        bibdata_numbered_titles(bibdata, num, "title-subpart", 5)
      end

      def bibdata_numbered_titles(bibdata, num, type, level)
        bibdata.xpath(ns("//bibdata/title[@type = '#{type}']")).each do |t|
          t.previous = t.dup
          t["type"] = "#{type}-with-numbering"
          lbl = ancillary_label(level, t["language"])
          t.children = l10n("#{lbl} #{num}: #{to_xml(t.children)}",
                            t["language"])
        end
      end

      def ancillary_label(level, lang)
        alt = lang == @lang ? "" : "_alt"
        @i18n.get["level#{level}_ancillary#{alt}"]
      end

      def norm_ref_entry_code(_ordinal, identifiers, _standard, datefn, _bib)
        ret = unbracket1(identifiers[:metanorma]) || identifiers[:sdo]
        if identifiers[:metanorma] && identifiers[:sdo]
          ret += " #{identifiers[:sdo]}"
        end
        "#{ret}#{datefn} "
      end

      def biblio_ref_entry_code(ordinal, ids, _standard, datefn, _bib)
        # standard and id = nil
        ret = ids[:ordinal] || ids[:content] || ids[:metanorma] ||
          "[#{ordinal}]"
        if ids[:sdo]
          ret = prefix_bracketed_ref(ret)
          ret += "#{ids[:sdo]}#{datefn} "
        else
          ret = prefix_bracketed_ref("#{ret}#{datefn}")
        end
        ret
      end

      def implicit_reference(bib)
        b = bib.at(ns("./docidentifier[@primary = 'true'][@type = 'BIPM']"))
        return true if @doctype == "brochure" && /^(CGPM|CIPM|CCDS|CCTF)[  ]
        (Resolution|Recommendation|Declaration|Decision|Recommendation|
        Meeting)/x
          .match?(b&.text)

        super
      end

      def omit_docid_prefix(prefix)
        %w(BIPM BIPM-long).include? prefix and return true
        super
      end

      def render_identifier(ident)
        ret = super
        ret[:sdo] = ret[:sdo]&.sub(/^(BIPM)([  ])(PV|CR)([  ])(\d.*)$/,
                                   "\\1\\2<strong>\\3</strong>,\\4\\5")
        ret
      end
    end
  end
end
end
