# frozen_string_literal: true

module ::FacebookDataDeletion
  # Completes a request that was flagged for review because the Facebook login belongs to a
  # staff account: removes the account's staff rights, anonymizes it and marks the request
  # completed. Run by an admin through `rake facebook_data_deletion:resolve[id]`.
  class DeletionRequest::Resolve
    include Service::Base

    params do
      attribute :deletion_request_id, :integer

      validates :deletion_request_id, presence: true
    end

    lock(:deletion_request_id) do
      model :deletion_request
      policy :needs_review
      model :linked_user, optional: true

      transaction do
        step :revoke_staff_rights
        step :anonymize_user
        step :mark_completed
      end
    end

    step :log_outcome

    private

    def fetch_deletion_request(params:)
      DeletionRequest.find_by(id: params.deletion_request_id)
    end

    def needs_review(deletion_request:)
      deletion_request.status == DeletionRequest::STATUS_NEEDS_REVIEW
    end

    # The account may already have been deleted by hand; then there is nothing left to anonymize.
    def fetch_linked_user(deletion_request:)
      deletion_request.user
    end

    def revoke_staff_rights(linked_user:)
      return if linked_user.nil?

      logger = StaffActionLogger.new(Discourse.system_user)
      if linked_user.admin?
        linked_user.revoke_admin!
        logger.log_revoke_admin(linked_user)
      end
      if linked_user.moderator?
        linked_user.revoke_moderation!
        logger.log_revoke_moderation(linked_user)
      end
    end

    # UserAnonymizer also removes the account's Facebook and other linked logins.
    def anonymize_user(linked_user:)
      return if linked_user.nil?

      UserAnonymizer.make_anonymous(linked_user, Discourse.system_user, anonymize_ip: "0.0.0.0")
    end

    def mark_completed(deletion_request:)
      deletion_request.update!(
        status: DeletionRequest::STATUS_COMPLETED,
        processed_at: Time.zone.now,
        facebook_uid: nil,
      )
    end

    def log_outcome(deletion_request:)
      Rails.logger.info(
        "[facebook-data-deletion] resolved deletion_request_id=#{deletion_request.id} " \
          "user_id=#{deletion_request.user_id.inspect} status=#{deletion_request.status}",
      )
    end
  end
end
