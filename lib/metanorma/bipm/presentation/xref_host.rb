require_relative "init"
require_relative "base_convert"

module Metanorma
  module Bipm
    module Presentation
    # Minimal xref host. The old HtmlConvert doubled as the object handed
    # to Xref.new; it carries the flavor's helper overrides but renders
    # no output.
    class XrefHost < Metanorma::Presentation::Convert
      def initialize(options)
        @libdir = File.dirname(__FILE__)
        super
      end

      include Metanorma::Generic::BaseConvert
      include BaseConvert
      include Init
    end
  end
end
end
