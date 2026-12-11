# frozen_string_literal: true

module ::FacebookDataDeletion
  class DeletionRequest < ::ActiveRecord::Base
    self.table_name = "facebook_data_deletion_requests"

    STATUS_PENDING = "pending"
    STATUS_COMPLETED = "completed"
    STATUS_FACEBOOK_LOGIN_REMOVED = "facebook_login_removed"
    STATUS_NOT_FOUND = "not_found"
    STATUS_NEEDS_REVIEW = "needs_review"
    STATUS_DECLINED = "declined"
    STATUSES = [
      STATUS_PENDING,
      STATUS_COMPLETED,
      STATUS_FACEBOOK_LOGIN_REMOVED,
      STATUS_NOT_FOUND,
      STATUS_NEEDS_REVIEW,
      STATUS_DECLINED,
    ].freeze

    CONFIRMATION_CODE_LENGTH = 20
    DECLINE_REASON_MAX_LENGTH = 1000
    # Processing normally takes seconds; a request still pending after this long has failed.
    STUCK_AFTER = 1.hour
    FACEBOOK_PROVIDER_NAME = "facebook"

    belongs_to :user, optional: true
    has_one :facebook_login,
            -> { where(provider_name: FACEBOOK_PROVIDER_NAME) },
            class_name: "UserAssociatedAccount",
            primary_key: :facebook_uid,
            foreign_key: :provider_uid

    validates :confirmation_code, presence: true, uniqueness: true
    # The Facebook user ID is Meta Platform Data, which has to be deleted at the user's request.
    # It is only kept until the request is finished; the status page needs just the code.
    validates :facebook_uid, presence: true, on: :create
    validates :status, inclusion: { in: STATUSES }
    validates :decline_reason, length: { maximum: DECLINE_REASON_MAX_LENGTH }

    before_validation :generate_confirmation_code, on: :create

    scope :needs_review, -> { where(status: STATUS_NEEDS_REVIEW) }
    scope :stuck, -> { where(status: STATUS_PENDING).where(created_at: ...STUCK_AFTER.ago) }

    def pending?
      status == STATUS_PENDING
    end

    def declined?
      status == STATUS_DECLINED
    end

    def status_url
      "#{Discourse.base_url}/facebook/data-deletion-request/#{confirmation_code}"
    end

    private

    def generate_confirmation_code
      self.confirmation_code ||= SecureRandom.alphanumeric(CONFIRMATION_CODE_LENGTH)
    end
  end
end

# == Schema Information
#
# Table name: facebook_data_deletion_requests
#
#  id                :bigint           not null, primary key
#  confirmation_code :string           not null
#  decline_reason    :text
#  facebook_uid      :string
#  processed_at      :datetime
#  status            :string           default("pending"), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  user_id           :integer
#
# Indexes
#
#  index_facebook_data_deletion_requests_on_confirmation_code  (confirmation_code) UNIQUE
#  index_facebook_data_deletion_requests_on_facebook_uid       (facebook_uid)
#  index_facebook_data_deletion_requests_on_status             (status)
#
