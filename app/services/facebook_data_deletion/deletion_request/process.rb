# frozen_string_literal: true

module ::FacebookDataDeletion
  class DeletionRequest::Process
    include Service::Base

    params do
      attribute :deletion_request_id, :integer

      validates :deletion_request_id, presence: true
    end

    lock(:deletion_request_id) do
      model :deletion_request
      policy :pending
      model :facebook_login, optional: true
      model :linked_user, optional: true

      only_if :without_linked_user do
        only_if(:orphaned_facebook_login) { step :remove_orphaned_facebook_login }
        step :mark_not_found
      end

      only_if :linked_staff_user do
        transaction do
          step :flag_for_review
          step :notify_admins
        end
      end

      only_if :linked_regular_user do
        transaction do
          step :anonymize_user
          step :mark_completed
        end
      end
    end

    step :log_outcome

    private

    def fetch_deletion_request(params:)
      DeletionRequest.find_by(id: params.deletion_request_id)
    end

    def pending(deletion_request:)
      deletion_request.pending?
    end

    def fetch_facebook_login(deletion_request:)
      deletion_request.facebook_login
    end

    def fetch_linked_user(facebook_login:)
      facebook_login&.user
    end

    def without_linked_user(linked_user:)
      linked_user.nil?
    end

    def orphaned_facebook_login(facebook_login:)
      facebook_login.present?
    end

    def remove_orphaned_facebook_login(facebook_login:)
      facebook_login.destroy!
    end

    def mark_not_found(deletion_request:)
      deletion_request.update!(
        status: DeletionRequest::STATUS_NOT_FOUND,
        processed_at: Time.zone.now,
        facebook_uid: nil,
      )
    end

    def linked_staff_user(linked_user:)
      return unless linked_user
      linked_user.staff?
    end

    # Staff accounts are never anonymized automatically; an admin has to handle these.
    # The Facebook user ID is kept until the admin resolves the request.
    def flag_for_review(deletion_request:, linked_user:)
      deletion_request.update!(
        status: DeletionRequest::STATUS_NEEDS_REVIEW,
        user: linked_user,
        processed_at: Time.zone.now,
      )
    end

    def notify_admins(deletion_request:, linked_user:)
      PostCreator.create!(
        Discourse.system_user,
        title:
          I18n.t(
            "facebook_data_deletion.admin_pm.title",
            username: linked_user.username,
            locale: SiteSetting.default_locale,
          ),
        raw:
          I18n.t(
            "facebook_data_deletion.admin_pm.body",
            id: deletion_request.id,
            username: linked_user.username,
            user_url: "#{Discourse.base_url}/admin/users/#{linked_user.id}/#{linked_user.username}",
            locale: SiteSetting.default_locale,
          ),
        archetype: Archetype.private_message,
        subtype: TopicSubtype.system_message,
        target_group_names: [Group[:admins].name],
        skip_validations: true,
      )
    end

    def linked_regular_user(linked_user:)
      return unless linked_user
      !linked_user.staff?
    end

    # UserAnonymizer also removes the Facebook login, after collecting its email for cleanup.
    def anonymize_user(linked_user:)
      UserAnonymizer.make_anonymous(linked_user, Discourse.system_user, anonymize_ip: "0.0.0.0")
    end

    def mark_completed(deletion_request:, linked_user:)
      deletion_request.update!(
        status: DeletionRequest::STATUS_COMPLETED,
        user: linked_user,
        processed_at: Time.zone.now,
        facebook_uid: nil,
      )
    end

    def log_outcome(deletion_request:)
      Rails.logger.info(
        "[facebook-data-deletion] deletion_request_id=#{deletion_request.id} " \
          "user_id=#{deletion_request.user_id.inspect} status=#{deletion_request.status}",
      )
    end
  end
end
