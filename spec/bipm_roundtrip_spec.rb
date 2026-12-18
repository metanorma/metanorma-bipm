# frozen_string_literal: true

require "bundler/setup"
require "rspec/matchers"
require "metanorma/bipm/document"
require_relative "support/roundtrip_helper"
require_relative "support/shared_roundtrip_examples"

# BIPM document XML round-trip
RSpec.describe Metanorma::Bipm::Document::Root do
  it_behaves_like "xml round-trip", flavor_dir: "bipm",
                                    doc_class: described_class
end
