# frozen_string_literal: true

module ::FacebookDataDeletion
  class RequestsController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    # Meta calls this server-to-server: no XHR header, no CSRF token, no session.
    skip_before_action :verify_authenticity_token, only: :create
    skip_before_action :check_xhr, :preload_json, :redirect_to_login_if_required
    skip_before_action :redirect_to_profile_if_required, raise: false

    def create
      data = SignedRequest.parse(params[:signed_request], SiteSetting.facebook_app_secret)
      if data.nil?
        Rails.logger.warn("[facebook-data-deletion] rejected request with invalid signed_request")
        return render json: { error: "invalid signed_request" }, status: :bad_request
      end

      deletion_request = DeletionRequest.create!(facebook_uid: data["user_id"].to_s)
      Jobs.enqueue(:process_facebook_data_deletion, deletion_request_id: deletion_request.id)

      render json: {
               url: deletion_request.status_url,
               confirmation_code: deletion_request.confirmation_code,
             }
    end

    def show
      @code = params[:code].to_s
      deletion_request = DeletionRequest.find_by(confirmation_code: @code)

      if deletion_request.nil?
        @message = I18n.t("facebook_data_deletion.status.unknown_code")
        return render :show, status: :not_found, layout: false
      end

      @message =
        I18n.t(
          "facebook_data_deletion.status.#{deletion_request.status}",
          site_name: SiteSetting.title,
        )
      @decline_reason = deletion_request.decline_reason if deletion_request.declined?
      render :show, layout: false
    end
  end
end
