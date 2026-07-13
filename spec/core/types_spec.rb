# frozen_string_literal: true

require "spec_helper"

RSpec.describe Soniox::Types::Value do
  it "returns immutable typed nested values and preserves unknown fields in extra" do
    page = Soniox::Types::FilesPage.new(files: [{id: "f1", filename: "a.wav", future: {enabled: true}}], next_page_cursor: nil)

    expect(page.files.first).to be_a(Soniox::Types::File)
    expect(page.files.first.extra[:future].enabled).to be(true)
    expect(page).to be_frozen
    expect(page.files).to be_frozen
    expect(page.to_h.dig(:files, 0, :future, :enabled)).to be(true)
  end
end
