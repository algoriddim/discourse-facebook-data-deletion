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
      UserAssociatedAccount.create!(provider_name: "facebook", provider_uid: uid, user: user)
    end

    it "anonymizes the linked user and removes the Facebook association" do
      user = Fabricate(:user)
      original_username = user.username
      original_email = user.email
      link_facebook_account(user)

      result = run_job

      expect(result.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      expect(result.user_id).to eq(user.id)
      expect(result.processed_at).to be_present
      expect(result.facebook_uid).to be_nil
      user.reload
      expect(user.username).not_to eq(original_username)
      expect(user.email).not_to eq(original_email)
      expect(UserAssociatedAccount.where(provider_name: "facebook", provider_uid: uid)).to be_empty
    end

    it "marks the request as not found when no user is linked" do
      result = run_job

      expect(result.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND)
      expect(result.facebook_uid).to be_nil
    end

    it "removes an orphaned Facebook login that has no user" do
      link_facebook_account(nil)

      expect(run_job.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND)
      expect(UserAssociatedAccount.where(provider_name: "facebook", provider_uid: uid)).to be_empty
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

    it "does nothing for a second request after the user was anonymized" do
      user = Fabricate(:user)
      link_facebook_account(user)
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

    it "leaves staff accounts alone and flags them for review" do
      admin = Fabricate(:admin)
      original_username = admin.username
      link_facebook_account(admin)

      result = run_job

      expect(result.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NEEDS_REVIEW)
      expect(result.facebook_uid).to eq(uid)
      expect(admin.reload.username).to eq(original_username)
      expect(UserAssociatedAccount.where(provider_uid: uid)).to exist
    end

    it "sends the admins group a PM about a request flagged for review" do
      moderator = Fabricate(:moderator)
      link_facebook_account(moderator)

      expect { run_job }.to change { Topic.private_messages.count }.by(1)

      topic = Topic.private_messages.last
      expect(topic.allowed_groups).to contain_exactly(Group[:admins])
      expect(topic.title).to include(moderator.username)
      expect(topic.first_post.raw).to include(
        "facebook_data_deletion:resolve[#{deletion_request.id}]",
      )
      expect(topic.first_post.raw).not_to include(uid)
    end

    it "does not log the Facebook user ID" do
      messages = track_log_messages { run_job }.infos

      expect(messages).to include(/deletion_request_id=#{deletion_request.id}/)
      expect(messages.join).not_to include(uid)
    end

    it "does not message admins when a regular user is anonymized" do
      link_facebook_account(Fabricate(:user))

      expect { run_job }.not_to change { Topic.private_messages.count }
    end

    it "does nothing for a request that was already processed" do
      deletion_request.update!(status: FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      user = Fabricate(:user)
      original_username = user.username
      link_facebook_account(user)

      run_job

      expect(user.reload.username).to eq(original_username)
    end
  end
end
