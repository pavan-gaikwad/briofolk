# @impl PROJECT_WORK.structure
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Deliverable < ApplicationRecord
  include Mentionable
  def mention_fields = %w[title]
  include PublicId
  include PhaseScoped
  def public_label = title
  has_many :submissions, dependent: :restrict_with_error
  has_many :deliverable_shares, dependent: :restrict_with_error

  # @impl GUEST_COLLABORATION.review
  def submit!(attributes, artifacts:)
    with_lock do
      unless %w[requested changes_requested].include?(status)
        errors.add(:base, "This work is already submitted or approved")
        raise ActiveRecord::RecordInvalid, self
      end
      submission = submissions.new(attributes)
      submission.artifacts = artifacts
      submission.save!
      update!(status: "submitted")
      submission
    end
  end

  def review!(submission, attributes)
    with_lock do
      raise ActiveRecord::RecordNotFound unless submission.deliverable_id == id
      existing = submission.reload.review
      return existing if existing && existing.outcome == attributes[:outcome] && existing.body.to_s == attributes[:body].to_s
      unless status == "submitted" && submissions.order(:id).last.id == submission.id && !existing
        errors.add(:base, "This version has already been reviewed or replaced. Reload the work.")
        raise ActiveRecord::RecordInvalid, self
      end
      review = submission.create_review!(attributes)
      update!(status: review.outcome)
      if review.outcome == "approved"
        project.decisions.create!(source: review, statement: "Approved: #{title}", user: review.user, engagement: review.engagement)
      end
      review
    end
  end

  validates :status, inclusion: { in: %w[requested submitted changes_requested approved] }
end
