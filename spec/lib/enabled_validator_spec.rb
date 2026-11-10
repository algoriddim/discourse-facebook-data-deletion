# frozen_string_literal: true

RSpec.describe FacebookDataDeletion::EnabledValidator do
  describe "#valid_value?" do
    subject(:validator) { described_class.new }

    it "always allows disabling the plugin" do
      SiteSetting.facebook_app_secret = ""

      expect(validator.valid_value?("f")).to eq(true)
    end

    it "allows enabling the plugin when the Facebook app secret is set" do
      SiteSetting.facebook_app_secret = "abc123"

      expect(validator.valid_value?("t")).to eq(true)
    end

    it "rejects enabling the plugin without a Facebook app secret" do
      SiteSetting.facebook_app_secret = ""

      expect(validator.valid_value?("t")).to eq(false)
    end
  end
end
