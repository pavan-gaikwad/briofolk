# @impl STUDIO_FOUNDATION.signup
# @impl STUDIO_FOUNDATION.isolation
class Studio < ApplicationRecord
  has_many :pm_assistant_threads, dependent: :destroy
  has_many :pm_assistant_runs, dependent: :destroy

  def pm_assistant_available? = pm_assistant_enabled? && PmAgent.configured?
  def pm_assistant_monthly_limit = PmAgent.monthly_turn_limit

  include PublicId
  def public_label = name
  # @impl STUDIO_FOUNDATION.calendar
  # @impl STUDIO_NOW.calendar
  validates :time_zone, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name) }

  def today
    Time.current.in_time_zone(time_zone).to_date
  end

  CURRENCIES = %w[USD EUR GBP AUD CAD SGD AED INR].freeze
  validates :currency, inclusion: { in: CURRENCIES }
  validate :fixed_currency
  has_one :email_identity, as: :owner, dependent: :destroy

  def reply_address
    email_identity&.verified_at ? email_identity.address : nil
  end

  # @impl STUDIO_CLIENTS.registry
  has_many :clients, dependent: :restrict_with_error
  has_many :engagements, dependent: :restrict_with_error
  has_many :projects, dependent: :restrict_with_error
  has_many :templates, dependent: :restrict_with_error
  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :people, dependent: :destroy
  has_many :invitations, dependent: :destroy
  normalizes :name, with: ->(value) { value.strip }
  validates :name, presence: true, length: { maximum: 100 }
  # @impl REPEAT_COLLABORATION.team
  def owner?(user)
    memberships.exists?(user: user, role: "owner")
  end

  def transfer_ownership!(actor:, membership_id:)
    with_lock do
      raise ActiveRecord::RecordNotFound unless owner?(actor)
      target = memberships.find(membership_id)
      memberships.find_by!(role: "owner").update!(role: "member")
      target.reload.update!(role: "owner")
    end
  end

  def remove_member!(actor:, membership_id:)
    with_lock do
      member = memberships.find(membership_id)
      raise ActiveRecord::RecordNotFound unless owner?(actor) || member.user_id == actor.id
      if member.owner?
        member.errors.add(:base, "Transfer ownership before leaving the studio.")
        raise ActiveRecord::RecordInvalid, member
      end
      solo_ids = projects.where(visibility: "private").joins(:project_memberships).group("projects.id").having("COUNT(project_memberships.id) = 1").select("projects.id")
      if ProjectMembership.where(project_id: solo_ids, user_id: member.user_id).exists?
        member.errors.add(:base, "Invite another member to your private project before leaving the studio.")
        raise ActiveRecord::RecordInvalid, member
      end
      ProjectMembership.where(user_id: member.user_id, project_id: projects.select(:id)).delete_all
      addresses = [ member.user.email_address, member.notification_email, member.email_identity&.address ].compact.uniq
      invitations.pending.where(email_address: addresses).update_all(revoked_at: Time.current)
      people_ids = people.where(user_id: member.user_id).select(:id)
      Task.where(project_id: projects.select(:id), assignee_id: people_ids).unfinished
        .update_all(assignee_id: nil, updated_at: Time.current, lock_version: Arel.sql("lock_version + 1"))
      member.destroy!
    end
  end

  private
    # @impl MONEY_TRACKING.currency
    def fixed_currency
      return unless persisted? && will_save_change_to_currency?
      self.class.where(id: id).lock.pick(:id)
      if projects.where.not(budget_amount: nil).exists? || MoneyEntry.joins(:project).exists?(projects: { studio_id: id }) || Engagement.joins(:project).exists?(projects: { studio_id: id })
        errors.add(:currency, "cannot change after a project budget, money record or engagement")
      end
    end
end
