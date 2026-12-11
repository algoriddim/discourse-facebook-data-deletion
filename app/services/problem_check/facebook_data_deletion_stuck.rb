# frozen_string_literal: true

# Warns on the admin dashboard when deletion requests are still pending long after Meta sent them,
# which means the background job failed. Admins retry them with
# `rake facebook_data_deletion:retry[id]`.
class ProblemCheck::FacebookDataDeletionStuck < ProblemCheck
  self.priority = "high"

  def call
    count = FacebookDataDeletion::DeletionRequest.stuck.count
    return no_problem if count.zero?

    problem(override_data: { count: })
  end
end
