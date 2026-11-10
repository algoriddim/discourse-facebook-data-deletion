# frozen_string_literal: true

Fabricator(:facebook_data_deletion_request, from: "FacebookDataDeletion::DeletionRequest") do
  facebook_uid { sequence(:facebook_uid) { |i| "100000#{i}" } }
end
