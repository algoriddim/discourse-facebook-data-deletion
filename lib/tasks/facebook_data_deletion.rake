# frozen_string_literal: true

# Discourse loads plugin rake files twice (through the Rails engine and through Rake.add_rakelib),
# which would append a second copy of every action and run each task twice.
return if Rake::Task.task_defined?("facebook_data_deletion:resolve")

desc "Lists Facebook data deletion requests for staff accounts that need an admin to resolve them"
task "facebook_data_deletion:needs_review" => :environment do
  requests = FacebookDataDeletion::DeletionRequest.needs_review.includes(:user).order(:id)

  if requests.empty?
    puts "No Facebook data deletion requests need review."
    next
  end

  requests.each do |request|
    user = request.user
    account = user ? "#{user.username} (user id #{user.id})" : "account no longer exists"
    puts "##{request.id}  facebook_uid=#{request.facebook_uid}  #{account}  requested #{request.created_at}"
  end
  puts
  puts "Delete the account:  rake \"facebook_data_deletion:resolve[ID]\""
  puts "Keep the account:    REASON=\"...\" rake \"facebook_data_deletion:decline[ID]\""
end

desc "Removes staff rights from the account of a flagged Facebook data deletion request, anonymizes it and marks the request completed"
task "facebook_data_deletion:resolve", [:id] => :environment do |_, args|
  FacebookDataDeletion::DeletionRequest::Resolve.call(params: { deletion_request_id: args[:id] }) do
    on_success do |deletion_request:, linked_user: nil|
      account =
        linked_user ? "Account #{linked_user.id} was anonymized." : "The account no longer existed."
      puts "Deletion request ##{deletion_request.id} completed. #{account}"
    end
    on_failed_contract do
      abort "Usage: rake \"facebook_data_deletion:resolve[ID]\" (list IDs with rake facebook_data_deletion:needs_review)"
    end
    on_model_not_found(:deletion_request) { abort "No deletion request with id #{args[:id]}." }
    on_failed_policy(:needs_review) do
      request = FacebookDataDeletion::DeletionRequest.find(args[:id])
      abort "Deletion request ##{request.id} has status #{request.status}, only needs_review requests can be resolved."
    end
    on_lock_not_acquired do
      abort "Deletion request ##{args[:id]} is being processed right now, try again."
    end
    on_failure { abort "Could not resolve deletion request ##{args[:id]}." }
  end
end

# The reason comes from an environment variable because rake splits task arguments on commas.
desc "Declines a flagged Facebook data deletion request and keeps the account. REASON is shown to the user on the status page"
task "facebook_data_deletion:decline", [:id] => :environment do |_, args|
  FacebookDataDeletion::DeletionRequest::Decline.call(
    params: {
      deletion_request_id: args[:id],
      reason: ENV["REASON"],
    },
  ) do
    on_success do |deletion_request:|
      puts "Deletion request ##{deletion_request.id} declined. The user sees this reason on the status page:"
      puts "  #{deletion_request.decline_reason}"
    end
    on_failed_contract do |contract|
      abort "#{contract.errors.full_messages.join(", ")}\n" \
              "Usage: REASON=\"Explain why the data is kept\" rake \"facebook_data_deletion:decline[ID]\""
    end
    on_model_not_found(:deletion_request) { abort "No deletion request with id #{args[:id]}." }
    on_failed_policy(:needs_review) do
      request = FacebookDataDeletion::DeletionRequest.find(args[:id])
      abort "Deletion request ##{request.id} has status #{request.status}, only needs_review requests can be declined."
    end
    on_lock_not_acquired do
      abort "Deletion request ##{args[:id]} is being processed right now, try again."
    end
    on_failure { abort "Could not decline deletion request ##{args[:id]}." }
  end
end

desc "Lists Facebook data deletion requests that are still pending because processing failed"
task "facebook_data_deletion:stuck" => :environment do
  requests = FacebookDataDeletion::DeletionRequest.stuck.order(:id)

  if requests.empty?
    puts "No Facebook data deletion requests are stuck."
    next
  end

  requests.each { |request| puts "##{request.id}  requested #{request.created_at}" }
  puts
  puts "Process one again (errors are shown here):  rake \"facebook_data_deletion:retry[ID]\""
end

desc "Processes a pending Facebook data deletion request again, in the foreground"
task "facebook_data_deletion:retry", [:id] => :environment do |_, args|
  FacebookDataDeletion::DeletionRequest::Process.call(params: { deletion_request_id: args[:id] }) do
    on_success do |deletion_request:|
      puts "Deletion request ##{deletion_request.id} processed, status: #{deletion_request.status}."
    end
    on_failed_contract do
      abort "Usage: rake \"facebook_data_deletion:retry[ID]\" (list IDs with rake facebook_data_deletion:stuck)"
    end
    on_model_not_found(:deletion_request) { abort "No deletion request with id #{args[:id]}." }
    on_failed_policy(:pending) do
      request = FacebookDataDeletion::DeletionRequest.find(args[:id])
      abort "Deletion request ##{request.id} has status #{request.status}, only pending requests can be retried."
    end
    on_lock_not_acquired do
      abort "Deletion request ##{args[:id]} is being processed right now, try again."
    end
    on_failure { abort "Could not process deletion request ##{args[:id]}." }
  end
end
