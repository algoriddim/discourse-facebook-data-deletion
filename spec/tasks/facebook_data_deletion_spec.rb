# frozen_string_literal: true

RSpec.describe "facebook_data_deletion rake tasks" do
  before do
    Rake::Task.clear
    silence_warnings { Discourse::Application.load_tasks }
  end

  fab!(:moderator)
  fab!(:deletion_request) do
    Fabricate(
      :facebook_data_deletion_request,
      status: FacebookDataDeletion::DeletionRequest::STATUS_NEEDS_REVIEW,
      user: moderator,
    )
  end

  it "defines each task only once when the rake file is loaded again" do
    Rake.load_rakefile File.expand_path("../../lib/tasks/facebook_data_deletion.rake", __dir__)

    expect(Rake::Task["facebook_data_deletion:resolve"].actions.size).to eq(1)
    expect(Rake::Task["facebook_data_deletion:needs_review"].actions.size).to eq(1)
  end

  describe "facebook_data_deletion:needs_review" do
    it "lists the requests that need review" do
      output = capture_stdout { Rake::Task["facebook_data_deletion:needs_review"].invoke }

      expect(output).to include("##{deletion_request.id}")
      expect(output).to include(moderator.username)
    end

    it "says when nothing needs review" do
      deletion_request.update!(status: FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED)

      output = capture_stdout { Rake::Task["facebook_data_deletion:needs_review"].invoke }

      expect(output).to include("No Facebook data deletion requests need review.")
    end
  end

  describe "facebook_data_deletion:resolve" do
    it "anonymizes the account and completes the request" do
      output =
        capture_stdout { Rake::Task["facebook_data_deletion:resolve"].invoke(deletion_request.id) }

      expect(output).to include("Deletion request ##{deletion_request.id} completed")
      expect(deletion_request.reload.status).to eq(
        FacebookDataDeletion::DeletionRequest::STATUS_COMPLETED,
      )
      expect(moderator.reload.moderator).to eq(false)
    end

    it "refuses a request that does not need review" do
      deletion_request.update!(status: FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND)

      expect {
        Rake::Task["facebook_data_deletion:resolve"].invoke(deletion_request.id)
      }.to raise_error(SystemExit).and output(
              /only needs_review requests can be resolved/,
            ).to_stderr

      expect(moderator.reload.moderator).to eq(true)
    end

    it "fails without an id" do
      expect { Rake::Task["facebook_data_deletion:resolve"].invoke }.to raise_error(
        SystemExit,
      ).and output(/Usage/).to_stderr
    end
  end

  describe "facebook_data_deletion:decline" do
    let(:reason) { "We have to keep staff records, so the account stays." }

    def with_reason(value)
      original = ENV["REASON"]
      ENV["REASON"] = value
      yield
    ensure
      ENV["REASON"] = original
    end

    it "declines the request with the reason from REASON and keeps the account" do
      output =
        capture_stdout do
          with_reason(reason) do
            Rake::Task["facebook_data_deletion:decline"].invoke(deletion_request.id)
          end
        end

      expect(output).to include("Deletion request ##{deletion_request.id} declined")
      expect(output).to include(reason)
      expect(deletion_request.reload.status).to eq(
        FacebookDataDeletion::DeletionRequest::STATUS_DECLINED,
      )
      expect(deletion_request.decline_reason).to eq(reason)
      expect(moderator.reload.moderator).to eq(true)
    end

    it "fails without a reason" do
      expect {
        with_reason(nil) do
          Rake::Task["facebook_data_deletion:decline"].invoke(deletion_request.id)
        end
      }.to raise_error(SystemExit).and output(/Reason can't be blank/).to_stderr

      expect(deletion_request.reload.status).to eq(
        FacebookDataDeletion::DeletionRequest::STATUS_NEEDS_REVIEW,
      )
    end
  end

  describe "facebook_data_deletion:stuck" do
    it "lists requests that have been pending for more than an hour" do
      stuck = Fabricate(:facebook_data_deletion_request, created_at: 2.hours.ago)

      output = capture_stdout { Rake::Task["facebook_data_deletion:stuck"].invoke }

      expect(output).to include("##{stuck.id}")
      expect(output).not_to include("##{deletion_request.id}")
      expect(output).not_to include(stuck.facebook_uid)
    end

    it "says when nothing is stuck" do
      output = capture_stdout { Rake::Task["facebook_data_deletion:stuck"].invoke }

      expect(output).to include("No Facebook data deletion requests are stuck.")
    end
  end

  describe "facebook_data_deletion:retry" do
    it "processes a pending request" do
      stuck = Fabricate(:facebook_data_deletion_request, created_at: 2.hours.ago)

      output = capture_stdout { Rake::Task["facebook_data_deletion:retry"].invoke(stuck.id) }

      expect(output).to include("Deletion request ##{stuck.id} processed, status: not_found.")
      expect(stuck.reload.status).to eq(FacebookDataDeletion::DeletionRequest::STATUS_NOT_FOUND)
    end

    it "refuses a request that is not pending" do
      expect {
        Rake::Task["facebook_data_deletion:retry"].invoke(deletion_request.id)
      }.to raise_error(SystemExit).and output(/only pending requests can be retried/).to_stderr
    end
  end
end
