# frozen_string_literal: true

RSpec.describe FacebookDataDeletion::DeletionRequest::Decline do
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

    let(:reason) { "We have to keep staff records for legal reasons." }
    let(:params) { { deletion_request_id: deletion_request.id, reason: } }

    context "without a reason" do
      let(:reason) { "  " }

      it { is_expected.to fail_a_contract }
    end

    context "with a reason that is too long" do
      let(:reason) { "a" * (FacebookDataDeletion::DeletionRequest::DECLINE_REASON_MAX_LENGTH + 1) }

      it { is_expected.to fail_a_contract }
    end

    context "when the deletion request does not exist" do
      let(:params) { { deletion_request_id: -1, reason: } }

      it { is_expected.to fail_to_find_a_model(:deletion_request) }
    end

    context "when the request does not need review" do
      before do
        deletion_request.update!(status: FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)
      end

      it { is_expected.to fail_a_policy(:needs_review) }
    end

    context "when the request needs review" do
      it { is_expected.to run_successfully }

      it "declines the request with the reason and clears the Facebook user ID" do
        result

        deletion_request.reload
        expect(deletion_request.status).to eq(
          FacebookDataDeletion::DeletionRequest::STATUS_DECLINED,
        )
        expect(deletion_request.decline_reason).to eq(reason)
        expect(deletion_request.processed_at).to be_present
        expect(deletion_request.facebook_uid).to be_nil
      end

      it "keeps the account and its staff rights" do
        original_username = admin.username

        result

        admin.reload
        expect(admin.username).to eq(original_username)
        expect(admin.admin).to eq(true)
      end
    end
  end
end
