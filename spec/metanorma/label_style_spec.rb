# frozen_string_literal: true

require "spec_helper"

require "kaleidl"
require "metanorma/html"

# The BIPM LADL label-style profile
RSpec.describe Metanorma::Bipm do
  it "loads and carries its style name" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    profile = Kaleidl.load_profile(path).to_h
    style = profile["instances"].find { |i| i["type"] == "LabelStyle" }
    expect(style["properties"]["name"]).to eq("Bipm Label Style")
  end

  it "resolves through the flavor gem's label style path" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    expect(Metanorma::Html::LabelProfile.path_for("bipm")).to eq(path)
  end

  it "declares its style's labellers" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    style = Kaleidl.load_profile(path).to_h["instances"]
      .find { |i| i["type"] == "LabelStyle" }
    expect(style["properties"]["labellers"]).to include(
      "id:clause_labeller", "id:subclause_labeller", "id:annex_labeller",
      "id:figure_labeller", "id:subfigure_labeller", "id:table_labeller",
      "id:note_labeller"
    )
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

  # isodoc prints "Figure A1.1-1" for a subfigure of annex figure A1.1.
  it "keeps the annex A prefix on annex subfigures" do
    path = File.expand_path("../../lib/metanorma/bipm/label_style.lml", __dir__)
    figure = lambda do |id|
      subfigure = { "id" => "#{id}s", "type" => "subfigure", "children" => [] }
      { "id" => id, "type" => "figure", "children" => [subfigure] }
    end
    clause = { "id" => "c1", "type" => "clause", "context" => "ClauseContext",
               "children" => [figure.call("f2")] }
    annex = { "id" => "a1", "type" => "annex", "context" => "AnnexContext",
              "children" => [figure.call("f1"), clause] }
    tree = { "id" => "doc", "type" => "document",
             "context" => "DocumentContext", "children" => [annex] }
    labels = Kaleidl::Engine.new(Kaleidl.load_profile(path)).label(tree)
      .labels_by_element_id

    expect(%w[f1s f2s].map { |id| [labels[id].value, labels[id].reference] })
      .to eq([["Figure A1.1-1"] * 2, ["Figure A1.2-1"] * 2])
  end
end
