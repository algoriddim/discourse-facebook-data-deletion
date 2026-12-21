# frozen_string_literal: true

RSpec.describe Jobs::ProcessFacebookDataDeletion do
  describe "#execute" do
    let(:uid) { "1234567890" }
    let!(:deletion_request) { Fabricate(:facebook_data_deletion_request, facebook_uid: uid) }

    def run_job
      described_class.new.execute(deletion_request_id: deletion_request.id)
      deletion_request.reload
    end

    def link_facebook_account(user)
      UserAssociatedAccount.create!(
        provider_name: "facebook",
        provider_uid: uid,
        user: user,
        info: {
          "name" => "Bruce Wayne",
          "email" => "bruce@facebook.example",
          "image" => "https://graph.facebook.com/v18.0/#{uid}/picture?width=480&height=480",
        },
      )
    end

    # Fabricated users have a password; an account created through Facebook login has none.
    def facebook_only(user)
      user.user_password.destroy!
      user.reload
    end

    def facebook_logins
      UserAssociatedAccount.where(provider_name: "facebook", provider_uid: uid)
    end

    context "when the account can only be logged in to with Facebook" do
      fab!(:user) { Fabricate(:user).tap { facebook_only(it) } }

      before { link_facebook_account(user) }

      it "anonymizes the account and removes the Facebook login" do
        original_username = user.username
        original_email = user.email

        result = run_job

        expect(result.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
        expect(result.user_id).to eq(user.id)
        expect(result.processed_at).to be_present
        expect(result.facebook_uid).to be_nil
        user.reload
        expect(user.username).not_to eq(original_username)
        expect(user.email).not_to eq(original_email)
        expect(facebook_logins).to be_empty
      end

      it "does not count password reset by email as another way to log in" do
        SiteSetting.enable_local_logins_via_email = true

        expect(run_job.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      end

      it "does not count a password when password login is disabled" do
        user.update!(password: "anotherawesomepassword")
        SiteSetting.enable_local_logins = false

        expect(run_job.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      end

      it "does not count a login from a provider that is disabled" do
        UserAssociatedAccount.create!(provider_name: "google_oauth2", provider_uid: "g-1", user:)

        expect(run_job.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      end

      it "does not message admins" do
        expect { run_job }.not_to change { Topic.private_messages.count }
      end

      it "does nothing for a second request after the account was anonymized" do
        run_job
        anonymized_username = user.reload.username

        second_request = Fabricate(:facebook_data_deletion_request, facebook_uid: uid)
        described_class.new.execute(deletion_request_id: second_request.id)

        expect(second_request.reload.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND,
        )
        expect(second_request.user_id).to be_nil
        expect(user.reload.username).to eq(anonymized_username)
      end
    end

    context "when the account can be logged in to another way" do
      fab!(:user)

      let!(:facebook_login) { link_facebook_account(user) }

      it "removes the Facebook login and keeps the account" do
        original_username = user.username
        original_email = user.email
        original_name = user.name

        result = run_job

        expect(result.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_FACEBOOK_LOGIN_REMOVED,
        )
        expect(result.user_id).to eq(user.id)
        expect(result.processed_at).to be_present
        expect(result.facebook_uid).to be_nil
        expect(facebook_logins).to be_empty
        user.reload
        expect(user.username).to eq(original_username)
        expect(user.email).to eq(original_email)
        expect(user.name).to eq(original_name)
        expect(user.has_password?).to eq(true)
      end

      it "keeps the account when it has a passkey" do
        facebook_only(user)
        Fabricate(:passkey_with_random_credential, user:)

        expect(run_job.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_FACEBOOK_LOGIN_REMOVED,
        )
      end

      it "keeps the account and its other login when it has another login provider" do
        facebook_only(user)
        SiteSetting.google_oauth2_client_id = "client-id"
        SiteSetting.google_oauth2_client_secret = "client-secret"
        SiteSetting.enable_google_oauth2_logins = true
        UserAssociatedAccount.create!(provider_name: "google_oauth2", provider_uid: "g-1", user:)

        expect(run_job.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_FACEBOOK_LOGIN_REMOVED,
        )
        expect(UserAssociatedAccount.where(user:).pluck(:provider_name)).to eq(["google_oauth2"])
      end

      it "removes the profile picture stored with the Facebook login" do
        picture = Fabricate(:upload, user:)
        facebook_login.update!(avatar_upload: picture)
        user.user_avatar.update!(selected_user_associated_account_id: facebook_login.id)
        user.update!(uploaded_avatar_id: picture.id)

        run_job

        expect(user.reload.uploaded_avatar_id).to be_nil
        expect(user.user_avatar.selected_user_associated_account_id).to be_nil
      end

      it "removes a profile picture that was downloaded from Facebook before Discourse stored it with the login" do
        picture =
          Fabricate(:upload, user:, origin: facebook_login.info["image"].sub("v18.0", "v2.8"))
        user.user_avatar.update!(custom_upload_id: picture.id)
        user.update!(uploaded_avatar_id: picture.id)

        run_job

        expect(user.reload.uploaded_avatar_id).to be_nil
        expect(user.user_avatar.custom_upload_id).to be_nil
      end

      it "removes an unused Facebook picture but keeps the picture the user chose" do
        facebook_picture =
          Fabricate(:upload, user:, origin: "https://scontent.xx.fbcdn.net/picture.jpg")
        gravatar = Fabricate(:upload, user:)
        user.user_avatar.update!(
          custom_upload_id: facebook_picture.id,
          gravatar_upload_id: gravatar.id,
        )
        user.update!(uploaded_avatar_id: gravatar.id)

        run_job

        expect(user.reload.uploaded_avatar_id).to eq(gravatar.id)
        expect(user.user_avatar.custom_upload_id).to be_nil
        expect(user.user_avatar.gravatar_upload_id).to eq(gravatar.id)
      end

      it "keeps a profile picture the user uploaded" do
        picture = Fabricate(:upload, user:)
        user.user_avatar.update!(custom_upload_id: picture.id)
        user.update!(uploaded_avatar_id: picture.id)

        run_job

        expect(user.reload.uploaded_avatar_id).to eq(picture.id)
        expect(user.user_avatar.custom_upload_id).to eq(picture.id)
      end

      it "keeps staff accounts without a review" do
        admin = Fabricate(:admin)
        facebook_login.update!(user: admin)

        expect { run_job }.not_to change { Topic.private_messages.count }
        expect(deletion_request.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_FACEBOOK_LOGIN_REMOVED,
        )
        expect(admin.reload.admin).to eq(true)
        expect(facebook_logins).to be_empty
      end
    end

    context "when a staff account can only be logged in to with Facebook" do
      fab!(:admin) { Fabricate(:admin).tap { facebook_only(it) } }

      before { link_facebook_account(admin) }

      it "leaves the account alone and flags it for review" do
        original_username = admin.username

        result = run_job

        expect(result.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NEEDS_REVIEW)
        expect(result.facebook_uid).to eq(uid)
        expect(admin.reload.username).to eq(original_username)
        expect(facebook_logins).to exist
      end

      it "sends the admins group a PM about the request" do
        expect { run_job }.to change { Topic.private_messages.count }.by(1)

        topic = Topic.private_messages.last
        expect(topic.allowed_groups).to contain_exactly(Group[:admins])
        expect(topic.title).to include(admin.username)
        expect(topic.first_post.raw).to include(
          "facebook_data_deletion:resolve[#{deletion_request.id}]",
        )
        expect(topic.first_post.raw).not_to include(uid)
      end
    end

    it "marks the request as not found when no user is linked" do
      result = run_job

      expect(result.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND)
      expect(result.facebook_uid).to be_nil
    end

    it "removes an orphaned Facebook login that has no user" do
      link_facebook_account(nil)

      expect(run_job.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND)
      expect(facebook_logins).to be_empty
    end

    it "ignores logins from other providers with the same ID" do
      user = Fabricate(:user)
      original_username = user.username
      UserAssociatedAccount.create!(provider_name: "google_oauth2", provider_uid: uid, user: user)

      expect(run_job.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND)
      expect(user.reload.username).to eq(original_username)
      expect(
        UserAssociatedAccount.where(provider_name: "google_oauth2", provider_uid: uid),
      ).to exist
    end

    it "does not log the Facebook user ID" do
      link_facebook_account(Fabricate(:user))

      messages = track_log_messages { run_job }.infos

      expect(messages).to include(/deletion_request_id=#{deletion_request.id}/)
      expect(messages.join).not_to include(uid)
    end

    it "does nothing for a request that was already processed" do
      deletion_request.update!(status: FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      user = Fabricate(:user)
      link_facebook_account(user)

      run_job

      expect(facebook_logins).to exist
    end
  end
end
