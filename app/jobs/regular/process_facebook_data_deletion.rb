# frozen_string_literal: true

module ::Jobs
  class ProcessFacebookDataDeletion < ::Jobs::Base
    def execute(args)
      ::FacebookDataDeletion::DeletionRequest::Process.call(
        params: {
          deletion_request_id: args[:deletion_request_id],
        },
      )
    end
  end
end
