# frozen_string_literal: true

module FacebookSignedRequestHelper
  def facebook_signed_request(payload, secret)
    encoded = Base64.urlsafe_encode64(payload.to_json, padding: false)
    sig = Base64.urlsafe_encode64(OpenSSL::HMAC.digest("SHA256", secret, encoded), padding: false)
    "#{sig}.#{encoded}"
  end
end
