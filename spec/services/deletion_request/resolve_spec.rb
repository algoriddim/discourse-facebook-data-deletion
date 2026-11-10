# frozen_string_literal: true

RSpec.describe FacebookDataDeletion::DeletionRequest::Resolve do
  describe ".call" do
    subject(:result) { described_class.call(params:) }

    fab!(:admin)
    fab!(:deletion_request) do
      Fabricate(
        :facebook_data_deletion_request,
        status: FacebookDataDeletion::DeletionRequest::STATUS_NEEDS_REVIEW,
        user: admin,
      )
    end

    let(:params) { { deletion_request_id: deletion_request.id } }

    context "without a deletion request id" do
      let(:params) { {} }

      it { is_expected.to fail_a_contract }
    end

    context "when the deletion request does not exist" do
      let(:params) { { deletion_request_id: -1 } }

      it { is_expected.to fail_to_find_a_model(:deletion_request) }
    end

    context "when the request does not need review" do
      before do
        deletion_request.update!(status: FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      end

      it { is_expected.to fail_a_policy(:needs_review) }

      it "does not touch the account" do
        expect { result }.not_to change { admin.reload.username }
      end
    end

    context "when the request needs review" do
      before do
        UserAssociatedAccount.create!(
          provider_name: "facebook",
          provider_uid: deletion_request.facebook_uid,
          user: admin,
        )
      end

      it { is_expected.to run_successfully }

      it "removes staff rights, anonymizes the account and completes the request" do
        original_username = admin.username

        result

        admin.reload
        expect(admin.admin).to eq(false)
        expect(admin.moderator).to eq(false)
        expect(admin.username).not_to eq(original_username)
        expect(UserAssociatedAccount.where(user: admin)).to be_empty
        expect(deletion_request.reload.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED,
        )
        expect(deletion_request.processed_at).to be_present
        expect(deletion_request.facebook_uid).to be_nil
      end

      it "logs the revoked staff rights" do
        expect { result }.to change {
          UserHistory.where(action: UserHistory.actions[:revoke_admin], target_user: admin).count
        }.by(1)
      end

      it "also removes moderator rights" do
        moderator = Fabricate(:moderator)
        deletion_request.update!(user: moderator)

        result

        expect(moderator.reload.moderator).to eq(false)
      end
    end

    context "when the account no longer exists" do
      before { deletion_request.update_columns(user_id: nil) }

      it "completes the request" do
        expect(result).to run_successfully
        expect(deletion_request.reload.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED,
        )
      end
    end
  end
end
