require "metanorma/presentation"

module Metanorma
  module Bipm
    module Presentation
    module BaseConvert
      def configuration
        Metanorma::Bipm.configuration
      end

      def middle_clause(_docxml)
        "//sections/*[not(local-name() = 'references')][not(.//references)]"
      end

      def table_footnote?(node)
        super && !node.ancestors.map(&:name).include?("quote")
      end
    end
  end
end
end
