# frozen_string_literal: true

RSpec.describe ProblemCheck::FacebookDataDeletionStuck do
  subject(:check) { described_class.new }

  describe ".call" do
    it "reports no problem while requests are pending for less than an hour" do
      Fabricate(:facebook_data_deletion_request, created_at: 10.minutes.ago)

      expect(check).to be_chill_about_it
    end

    it "reports a problem when a request has been pending for more than an hour" do
      Fabricate(:facebook_data_deletion_request, created_at: 2.hours.ago)

      expect(check).to have_a_problem.with_priority("high").with_message(
        "A Facebook data deletion request has been waiting for more than an hour, so its processing failed. Run `rake facebook_data_deletion:stuck` on the server to see it.",
      )
    end
  end
end
