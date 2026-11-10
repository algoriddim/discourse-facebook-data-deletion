# frozen_string_literal: true

require "base64"
require "openssl"

module ::FacebookDataDeletion
  # Parses and verifies Meta's `signed_request` parameter:
  # "<base64url HMAC-SHA256 signature>.<base64url JSON payload>",
  # signed with the Facebook app secret.
  module SignedRequest
    # Returns the decoded payload hash, or nil if the request is malformed
    # or the signature does not match.
    def self.parse(signed_request, secret)
      return nil if secret.blank?

      encoded_sig, payload = signed_request.to_s.split(".", 2)
      return nil if encoded_sig.blank? || payload.blank?

      sig = Base64.urlsafe_decode64(encoded_sig)
      expected = OpenSSL::HMAC.digest("SHA256", secret, payload)
      return nil unless ActiveSupport::SecurityUtils.secure_compare(sig, expected)

      data = JSON.parse(Base64.urlsafe_decode64(payload))
      return nil unless data.is_a?(Hash)
      return nil unless data["algorithm"].to_s.upcase == "HMAC-SHA256"
      return nil if data["user_id"].blank?

      data
    rescue ArgumentError, JSON::ParserError
      nil
    end
  end
end
