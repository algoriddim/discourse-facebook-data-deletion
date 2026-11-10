# frozen_string_literal: true

RSpec.describe ProblemCheck::FacebookDataDeletionNeedsReview do
  subject(:check) { described_class.new }

  describe ".call" do
    it "reports no problem when nothing needs review" do
      Fabricate(
        :facebook_data_deletion_request,
        status: FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED,
      )

      expect(check).to be_chill_about_it
    end

    it "reports a problem while requests need review" do
      Fabricate.times(
        2,
        :facebook_data_deletion_request,
        status: FacebookDataDeletion::DeletionRequest::STATUS_NEEDS_REVIEW,
      )

      expect(check).to have_a_problem.with_priority("high").with_message(
        "2 Facebook data deletion requests for staff accounts need review. Run `rake facebook_data_deletion:needs_review` on the server to see them.",
      )
    end
  end
end
