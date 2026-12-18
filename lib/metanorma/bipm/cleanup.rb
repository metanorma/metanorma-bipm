module Metanorma
  module Bipm
    class Cleanup < Metanorma::Generic::Cleanup
      def boilerplate_file(_xmldoc)
        File.join(File.dirname(__FILE__), "boilerplate-#{@lang}.adoc")
      end

      def section_names_terms_cleanup(xml); end

      def section_names_refs_cleanup(xml); end

      def mathml_mi_italics
        { uppergreek: false, upperroman: false,
          lowergreek: false, lowerroman: true }
      end

      def xref_to_eref(elem, name)
        if elem.at("//bibitem[@anchor = '#{elem['target']}']/" \
                   "docidentifier[@type = 'BIPM-long']")
          elem["style"] = "BIPM-long"
        end
        super
      end

      def bibdata_docidentifier_cleanup(isoxml)
        bibdata_docidentifier_i18n(isoxml)
        super
      end

      def bibdata_docidentifier_i18n(isoxml)
        id, parts = bibdata_docidentifier_i18n_prep(isoxml)
        parts.empty? and return
        id_alt = id.dup
        id.next = id_alt
        id_alt["type"] = "BIPM-parent-document"
        id_alt.delete("primary")
        bibdata_docidentifier_enhance(id, parts)
      end

      def bibdata_docidentifier_i18n_prep(isoxml)
        id = isoxml.at("//bibdata/docidentifier[@type = 'BIPM']")
        parts = %w(appendix annexid part subpart).each_with_object({}) do |w, m|
          dn = isoxml.at("//bibdata/ext/structuredidentifier/#{w}") and
            m[w] = dn.text
        end
        [id, parts]
      end

      # not language-specific, just space-delimited
      def bibdata_docidentifier_enhance(id, parts)
        ret = ""
        p = parts["part"] and ret += "-#{p}"
        p = parts["subpart"] and ret += "-#{p}"
        p = parts["appendix"] and ret += " A#{p}"
        p = parts["annexid"] and ret += ".#{p}"
        id.children = "#{id.text}#{ret}"
      end

      def sections_variant_title_cleanup(xml)
        path = section_containers.map { |x| "./ancestor::#{x}" }.join(" | ")
        xml.xpath("//p[@variant_title]").each do |p|
          p.name = "variant-title"
          p.delete("variant_title")
          p.xpath("(#{path})[last()]")
            .each { |sect| variant_title_move(p, sect) }
        end
      end

      def variant_title_move(para, sect)
        para.remove
        (ins = sect.at("./title") and ins.next = para) or
          sect.add_first_child(para)
      end
    end
  end
end
