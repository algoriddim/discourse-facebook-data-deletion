# frozen_string_literal: true

module ::FacebookDataDeletion
  # Closes a request flagged for review without deleting the account, for example when the law
  # requires keeping it. Meta requires a justification for any refusal, so the reason is shown to
  # the user on the status page. Run by an admin through `rake facebook_data_deletion:decline[id]`.
  class DeletionRequest::Decline
    include Service::Base

    params do
      attribute :deletion_request_id, :integer
      attribute :reason, :string

      validates :deletion_request_id, presence: true
      validates :reason,
                presence: true,
                length: {
                  maximum: DeletionRequest::DECLINE_REASON_MAX_LENGTH,
                }
    end

    lock(:deletion_request_id) do
      model :deletion_request
      policy :needs_review
      step :mark_declined
    end

    step :log_outcome

    private

    def fetch_deletion_request(params:)
      DeletionRequest.find_by(id: params.deletion_request_id)
    end

    def needs_review(deletion_request:)
      deletion_request.status == DeletionRequest::STATUS_NEEDS_REVIEW
    end

    def mark_declined(deletion_request:, params:)
      deletion_request.update!(
        status: DeletionRequest::STATUS_DECLINED,
        decline_reason: params.reason.strip,
        processed_at: Time.zone.now,
        facebook_uid: nil,
      )
    end

    def log_outcome(deletion_request:)
      Rails.logger.info(
        "[facebook-data-deletion] declined deletion_request_id=#{deletion_request.id} " \
          "user_id=#{deletion_request.user_id.inspect} status=#{deletion_request.status}",
      )
    end
  end
end
