# frozen_string_literal: true

require "spec_helper"

require "kaleidl"

RSpec.describe "the BIPM LADL label-style profile" do
  it "loads and carries its style name" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    profile = Kaleidl.load_profile(path)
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

  # isodoc prints "Figure 2-1" for a subfigure.
  it "numbers subfigures 1, 2 within their figure" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    subfigures = %w[s1 s2].map do |id|
      { "id" => id, "type" => "subfigure", "children" => [] }
    end
    tree = {
      "id" => "doc", "type" => "document", "context" => "DocumentContext",
      "children" => [
        { "id" => "f1", "type" => "figure", "children" => [] },
        { "id" => "f2", "type" => "figure", "children" => subfigures },
      ]
    }
    labels = Kaleidl::Engine.new(Kaleidl.load_profile(path)).label(tree)
      .labels_by_element_id

    expect(%w[s1 s2].map { |id| labels[id].value })
      .to eq(["Figure 2-1", "Figure 2-2"])
  end
end
