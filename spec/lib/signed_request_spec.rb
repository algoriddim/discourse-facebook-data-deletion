# frozen_string_literal: true

RSpec.describe FacebookDataDeletion::SignedRequest do
  include FacebookSignedRequestHelper

  let(:secret) { "app-secret" }
  let(:payload) do
    { "algorithm" => "HMAC-SHA256", "user_id" => "1234567890", "issued_at" => Time.now.to_i }
  end

  describe ".parse" do
    it "returns the payload for a valid signature" do
      data = described_class.parse(facebook_signed_request(payload, secret), secret)
      expect(data["user_id"]).to eq("1234567890")
    end

    it "rejects a request signed with a different secret" do
      expect(described_class.parse(facebook_signed_request(payload, "other"), secret)).to be_nil
    end

    it "rejects a tampered payload" do
      sig, = facebook_signed_request(payload, secret).split(".")
      tampered = Base64.urlsafe_encode64(payload.merge("user_id" => "999").to_json, padding: false)
      expect(described_class.parse("#{sig}.#{tampered}", secret)).to be_nil
    end

    it "rejects an unexpected algorithm" do
      request = facebook_signed_request(payload.merge("algorithm" => "none"), secret)
      expect(described_class.parse(request, secret)).to be_nil
    end

    it "rejects malformed input" do
      expect(described_class.parse(nil, secret)).to be_nil
      expect(described_class.parse("", secret)).to be_nil
      expect(described_class.parse("not-a-signed-request", secret)).to be_nil
      expect(described_class.parse("!!!.!!!", secret)).to be_nil
    end

    it "rejects everything when no secret is configured" do
      expect(described_class.parse(facebook_signed_request(payload, ""), "")).to be_nil
    end
  end
end
