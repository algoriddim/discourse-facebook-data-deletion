# frozen_string_literal: true

# Keeps a warning on the admin dashboard while deletion requests for staff accounts wait for an
# admin to resolve them with `rake facebook_data_deletion:resolve[id]`.
class ProblemCheck::FacebookDataDeletionNeedsReview < ProblemCheck
  self.priority = "high"

  def call
    count = FacebookDataDeletion::DeletionRequest.needs_review.count
    return no_problem if count.zero?

    problem(override_data: { count: })
  end
end
