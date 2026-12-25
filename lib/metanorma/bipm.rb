require "metanorma-core"
require "metanorma/bipm/document"
require "metanorma-generic"
require "metanorma/bipm/processor"
require "metanorma/bipm/converter"
require "metanorma/bipm/cleanup"
require "metanorma/bipm/validate"

module Metanorma
  module Bipm
    autoload :CitationStyle, "metanorma/bipm/citation_style"

    def self.fonts_used
      {
        html: ["Times New Roman", "STIX", "Courier New"],
        pdf: ["Arial", "Times New Roman", "Work Sans", "STIX"],
      }
    end

    class Configuration < Metanorma::Generic::Configuration
      def initialize(*args)
        super
        html_configs ||= File.join(File.expand_path("config", __dir__),
                                   "bipm_html.yml")
      end
    end

    class << self
      extend Forwardable

      # The flavor configuration lives on the current Ractor's Context, not
      # in a module ivar, so a worker Ractor never reads main-Ractor state.
      def configuration
        configs = Metanorma::Context.current.fetch(:flavor_configurations) { {} }
        configs[self] ||= Configuration.new
      end

      def configuration=(config)
        configs = Metanorma::Context.current.fetch(:flavor_configurations) { {} }
        configs[self] = config
      end

      Configuration::CONFIG_ATTRS.each do |attr_name|
        def_delegator :configuration, attr_name
      end

      def configure
        yield(configuration)
      end
    end

    configure {}
    autoload :Document, "metanorma/bipm/document"
  end
end
Metanorma::Registry.instance.register(Metanorma::Bipm::Processor)

# Registry styling: the flavor owns its index theme, registered
# programmatically with the metanorma-document theme system.
begin
  require "metanorma/html"
  Metanorma::Html::Theme.register_themes_dir(
    File.expand_path("bipm/themes", __dir__),
  )
rescue LoadError
  # metanorma-document unavailable; registry styling inert
end
