# frozen_string_literal: true

RSpec.describe FacebookDataDeletion::DeletionRequest do
  describe "#create" do
    it "generates a confirmation code and starts as pending" do
      deletion_request = Fabricate(:facebook_data_deletion_request)

      expect(deletion_request.confirmation_code).to match(/\A[A-Za-z0-9]{20}\z/)
      expect(deletion_request).to be_pending
    end

    it "requires the Facebook user ID" do
      expect(described_class.new(facebook_uid: nil)).not_to be_valid
    end
  end

  describe "#update" do
    it "allows clearing the Facebook user ID once the request exists" do
      deletion_request = Fabricate(:facebook_data_deletion_request)

      expect(deletion_request.update(facebook_uid: nil)).to eq(true)
    end
  end

  describe "#status_url" do
    it "points to the public status page for the confirmation code" do
      deletion_request = Fabricate(:facebook_data_deletion_request)

      expect(deletion_request.status_url).to eq(
        "#{Discourse.base_url}/facebook/data-deletion-request/#{deletion_request.confirmation_code}",
      )
    end
  end

  describe ".needs_review" do
    it "returns only requests waiting for an admin" do
      flagged =
        Fabricate(:facebook_data_deletion_request, status: described_class::STATUS_NEEDS_REVIEW)
      Fabricate(:facebook_data_deletion_request, status: described_class::STATUS_COMPLETED)

      expect(described_class.needs_review).to contain_exactly(flagged)
    end
  end

  describe ".stuck" do
    it "returns only requests that have been pending for more than an hour" do
      stuck = Fabricate(:facebook_data_deletion_request, created_at: 61.minutes.ago)
      Fabricate(:facebook_data_deletion_request, created_at: 59.minutes.ago)
      Fabricate(
        :facebook_data_deletion_request,
        status: described_class::STATUS_NEEDS_REVIEW,
        created_at: 2.hours.ago,
      )

      expect(described_class.stuck).to contain_exactly(stuck)
    end
  end
end
