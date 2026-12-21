require "spec_helper"

RSpec.describe Metanorma::Bipm do
  it "declares cover and header logo slots in the BIPM theme" do
    theme = Metanorma::Html::Theme.load(:bipm)
    expect(theme.logo_slots_for("cover")).not_to be_empty
    expect(theme.logo_slots_for("header")).not_to be_empty
    expect(theme.logos.map(&:file)).to include("bipm-logo.svg")
  end
end
