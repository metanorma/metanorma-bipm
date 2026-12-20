# frozen_string_literal: true

require "spec_helper"

require "kaleidl"

# The BIPM LADL label-style profile
RSpec.describe Metanorma::Bipm do
  it "loads and carries its style name" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    profile = Kaleidl.load_profile(path).to_h
    style = profile["instances"].find { |i| i["type"] == "LabelStyle" }
    expect(style["properties"]["name"]).to eq("Bipm Label Style")
  end

  it "numbers annexes 1, 2 and prefixes their contents with A" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    tree = {
      "id" => "doc", "type" => "document", "context" => "DocumentContext",
      "children" => [
        { "id" => "a1", "type" => "annex", "context" => "AnnexContext",
          "children" => [{ "id" => "a1c1", "type" => "clause",
                           "children" => [] },
                         { "id" => "a1t1", "type" => "table",
                           "children" => [] }] },
        { "id" => "a2", "type" => "annex", "children" => [] },
      ]
    }
    labels = Kaleidl::Engine.new(Kaleidl.load_profile(path)).label(tree)
      .labels_by_element_id

    expect(%w[a1 a2 a1c1 a1t1].map { |id| labels[id].value })
      .to eq(["Annex 1", "Annex 2", "A1.1", "Table A1.1"])
  end
end
