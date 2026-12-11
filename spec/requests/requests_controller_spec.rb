# frozen_string_literal: true

RSpec.describe FacebookDataDeletion::RequestsController do
  include FacebookSignedRequestHelper

  let(:secret) { "abc123" }
  let(:payload) do
    { "algorithm" => "HMAC-SHA256", "user_id" => "1234567890", "issued_at" => Time.now.to_i }
  end

  before do
    SiteSetting.facebook_app_secret = secret
    SiteSetting.facebook_data_deletion_enabled = true
  end

  describe "#create" do
    it "stores the request, enqueues the job and returns the status URL and confirmation code" do
      post "/facebook/data-deletion-request",
           params: {
             signed_request: facebook_signed_request(payload, secret),
           }

      expect(response.status).to eq(200)
      code = response.parsed_body["confirmation_code"]
      expect(response.parsed_body["url"]).to eq(
        "#{Discourse.base_url}/facebook/data-deletion-request/#{code}",
      )

      stored = FacebookDataDeletion::DeletionRequest.find_by(confirmation_code: code)
      expect(stored.facebook_uid).to eq("1234567890")
      expect(stored).to be_pending
      expect(
        job_enqueued?(
          job: :process_facebook_data_deletion,
          args: {
            deletion_request_id: stored.id,
          },
        ),
      ).to eq(true)
    end

    it "rejects a request signed with the wrong secret" do
      post "/facebook/data-deletion-request",
           params: {
             signed_request: facebook_signed_request(payload, "wrong-secret"),
           }

      expect(response.status).to eq(400)
      expect(FacebookDataDeletion::DeletionRequest.count).to eq(0)
      expect(Jobs::ProcessFacebookDataDeletion.jobs.size).to eq(0)
    end

    it "returns 404 when the plugin is disabled" do
      SiteSetting.facebook_data_deletion_enabled = false

      post "/facebook/data-deletion-request",
           params: {
             signed_request: facebook_signed_request(payload, secret),
           }

      expect(response.status).to eq(404)
    end
  end

  describe "#show" do
    it "shows the status of a known request" do
      deletion_request =
        Fabricate(
          :facebook_data_deletion_request,
          status: FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED,
        )

      get "/facebook/data-deletion-request/#{deletion_request.confirmation_code}"

      expect(response.status).to eq(200)
      expect(response.body).to include(deletion_request.confirmation_code)
      expect(response.body).to include("Your data has been deleted from #{SiteSetting.title}.")
    end

    it "tells the person their account was kept when only the Facebook login was removed" do
      deletion_request =
        Fabricate(
          :facebook_data_deletion_request,
          status: FacebookDataDeletion::DeletionRequest::STATUS_FACEBOOK_LOGIN_REMOVED,
        )

      get "/facebook/data-deletion-request/#{deletion_request.confirmation_code}"

      expect(response.status).to eq(200)
      expect(response.body).to include("You can still log in to your account without Facebook.")
    end

    it "shows the reason of a declined request, escaped" do
      deletion_request =
        Fabricate(
          :facebook_data_deletion_request,
          status: FacebookDataDeletion::DeletionRequest::STATUS_DECLINED,
          decline_reason: "Required by law <script>alert(1)</script>",
        )

      get "/facebook/data-deletion-request/#{deletion_request.confirmation_code}"

      expect(response.status).to eq(200)
      expect(response.body).to include(I18n.t("facebook_data_deletion.status.declined"))
      expect(response.body).to include("Required by law &lt;script&gt;")
      expect(response.body).not_to include("<script>alert(1)</script>")
    end

    it "returns 404 for an unknown code" do
      get "/facebook/data-deletion-request/doesnotexist"

      expect(response.status).to eq(404)
      expect(response.body).to include(I18n.t("facebook_data_deletion.status.unknown_code"))
    end
  end
end
