module Metanorma
  module Bipm
    class I18n < Metanorma::Generic::I18n
      def configuration
        Metanorma::Bipm.configuration
      end
    end
  end
end
