# frozen_string_literal: true

module ::FacebookDataDeletion
  # Handles a deletion request from Meta for the forum account linked to the Facebook user ID:
  #
  # - The account can still be logged in to without Facebook (password, passkey or another
  #   login provider): only the Facebook login and the profile picture it brought are removed.
  # - Facebook is the only way to log in: a regular account is anonymized, a staff account is
  #   flagged for an admin to review.
  class DeletionRequest::Process
    include Service::Base

    FACEBOOK_PICTURE_HOST = /(\A|\.)(facebook\.com|fbcdn\.net|fbsbx\.com)\z/i

    params do
      attribute :deletion_request_id, :integer

      validates :deletion_request_id, presence: true
    end

    lock(:deletion_request_id) do
      model :deletion_request
      policy :pending
      model :facebook_login, optional: true
      model :linked_user, optional: true
      # Decided once up front: removing the Facebook login changes the account's login methods.
      step :choose_outcome

      only_if :without_linked_user do
        only_if(:orphaned_facebook_login) { step :remove_orphaned_facebook_login }
        step :mark_not_found
      end

      only_if :keeps_account do
        transaction do
          step :remove_facebook_picture
          step :remove_facebook_login
          step :mark_facebook_login_removed
        end
      end

      only_if :needs_review do
        transaction do
          step :flag_for_review
          step :notify_admins
        end
      end

      only_if :anonymizes_account do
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

    def choose_outcome(linked_user:)
      context[:outcome] = if linked_user.nil?
        :not_found
      elsif other_login_method?(linked_user)
        :keep_account
      elsif linked_user.staff?
        :needs_review
      else
        :anonymize
      end
    end

    # Every account can reset its password by email, so that doesn't count as another way to log
    # in: otherwise no account would ever be anonymized. Only methods the site has enabled count.
    def other_login_method?(user)
      return true if SiteSetting.enable_local_logins && user.has_password?
      return true if SiteSetting.enable_passkeys && user.passkey_credential_ids.any?

      other_providers =
        Discourse.enabled_authenticators.map(&:name) - [DeletionRequest::FACEBOOK_PROVIDER_NAME]
      user.user_associated_accounts.where(provider_name: other_providers).exists?
    end

    def without_linked_user(outcome:)
      outcome == :not_found
    end

    def keeps_account(outcome:)
      outcome == :keep_account
    end

    def needs_review(outcome:)
      outcome == :needs_review
    end

    def anonymizes_account(outcome:)
      outcome == :anonymize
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

    # The Facebook picture is either the Facebook login's own avatar upload, or, for pictures
    # imported before Discourse stored avatars on the login, a custom avatar downloaded from
    # Facebook. Both are cleared; the account falls back to the default avatar. The email address
    # is kept: the account needs it, and it is the person's own address.
    def remove_facebook_picture(linked_user:, facebook_login:)
      linked_user.with_lock do
        avatar = linked_user.user_avatar
        picture_ids = [facebook_login.avatar_upload_id]
        picture_ids << avatar.custom_upload_id if facebook_picture?(avatar&.custom_upload)
        if facebook_picture?(linked_user.uploaded_avatar)
          picture_ids << linked_user.uploaded_avatar_id
        end
        picture_ids = picture_ids.compact

        if avatar && picture_ids.include?(avatar.custom_upload_id)
          avatar.update!(custom_upload_id: nil)
        end
        if picture_ids.include?(linked_user.uploaded_avatar_id)
          linked_user.update!(uploaded_avatar_id: nil)
        end
      end
    end

    def facebook_picture?(upload)
      host = upload&.origin.present? && URI.parse(upload.origin).host
      host.present? && FACEBOOK_PICTURE_HOST.match?(host)
    rescue URI::InvalidURIError
      false
    end

    # Deletes the Facebook user ID and the name, email and picture URL Facebook sent at login.
    def remove_facebook_login(facebook_login:)
      facebook_login.destroy!
    end

    def mark_facebook_login_removed(deletion_request:, linked_user:)
      deletion_request.update!(
        status: DeletionRequest::STATUS_FACEBOOK_LOGIN_REMOVED,
        user: linked_user,
        processed_at: Time.zone.now,
        facebook_uid: nil,
      )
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
