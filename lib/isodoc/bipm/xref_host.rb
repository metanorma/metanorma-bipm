require_relative "init"
require_relative "base_convert"

module IsoDoc
  module Bipm
    # Minimal xref host. The old HtmlConvert doubled as the object handed
    # to Xref.new; it carries the flavor's helper overrides but renders
    # no output.
    class XrefHost < IsoDoc::Convert
      def initialize(options)
        @libdir = File.dirname(__FILE__)
        super
      end

      include IsoDoc::Generic::BaseConvert
      include BaseConvert
      include Init
    end
  end
end
