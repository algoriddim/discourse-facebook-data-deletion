# frozen_string_literal: true

# name: discourse-facebook-data-deletion
# about: Handles Meta's Data Deletion Request Callback for users who logged in with Facebook
# version: 0.1.0
# authors: Algoriddim
# url: https://github.com/algoriddim/discourse-facebook-data-deletion
# required_version: 2026.10.0

enabled_site_setting :facebook_data_deletion_enabled

module ::FacebookDataDeletion
  PLUGIN_NAME = "discourse-facebook-data-deletion"
end

require_relative "lib/facebook_data_deletion/engine"

after_initialize do
  register_problem_check ProblemCheck::FacebookDataDeletionNeedsReview
  register_problem_check ProblemCheck::FacebookDataDeletionStuck
end
