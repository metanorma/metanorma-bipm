# frozen_string_literal: true

require "metanorma/standoc"

module Metanorma
  module Bipm::Document
    # The BIPM metanorma extension: the legacy BIPM pipeline places the
    # document's <UnitsML> collection directly after <semantic-metadata>,
    # ahead of <presentation-metadata>.
    class MetanormaExtension < Lutaml::Model::Serializable
      attribute :semantic_metadata,
                Metanorma::Standoc::Document::Metadata::SemanticMetadata
      attribute :presentation_metadata,
                Metanorma::Standoc::Document::Metadata::PresentationMetadata
      attribute :attachment,
                Metanorma::Standoc::Document::Metadata::MetanormaExtension::Attachment,
                collection: true
      attribute :table,
                Metanorma::Document::Components::Tables::TableBlock,
                collection: true
      attribute :unitsml,
                Metanorma::Standoc::Document::Metadata::Unitsml::UnitsmlRoot
      attribute :source_highlighter_css, :string
      attribute :metanorma,
                "Metanorma::Standoc::Document::Metadata::MetanormaSourceContainer"

      xml do
        element "metanorma-extension"
        map_element "semantic-metadata", to: :semantic_metadata
        map_element "UnitsML", to: :unitsml
        map_element "presentation-metadata", to: :presentation_metadata
        map_element "attachment", to: :attachment
        map_element "table", to: :table
        map_element "source-highlighter-css", to: :source_highlighter_css
        map_element "metanorma", to: :metanorma
      end
    end
  end
end
