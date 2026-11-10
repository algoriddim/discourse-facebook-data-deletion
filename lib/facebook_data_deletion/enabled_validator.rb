# frozen_string_literal: true

module ::FacebookDataDeletion
  # Without the app secret every callback from Meta would be rejected as unsigned.
  class EnabledValidator
    def initialize(opts = {})
      @opts = opts
    end

    def valid_value?(val)
      return true if val == false || val == "f" || val == "false"

      SiteSetting.facebook_app_secret.present?
    end

    def error_message
      I18n.t("facebook_data_deletion.errors.app_secret_missing")
    end
  end
end
