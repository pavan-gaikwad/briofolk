# @impl PROJECT_WORK.history
module PlannedDates
  extend ActiveSupport::Concern

  included do
    class_attribute :planned_date_fields, default: %w[target_on]
    attr_accessor :plan_actor
    has_many :date_changes, as: :subject, class_name: "PlanChange", dependent: :restrict_with_error
    validate :valid_calendar_dates
    validate :plan_actor_present
    after_save :record_plan_changes
  end

  private
    def valid_calendar_dates
      (planned_date_fields + (respond_to?(:actual_on) ? %w[actual_on] : [])).each do |field|
        raw = public_send("#{field}_before_type_cast")
        next if raw.blank? || raw.is_a?(Date)
        valid = raw.is_a?(String) && raw.match?(/\A\d{4}-\d{2}-\d{2}\z/) && Date.iso8601(raw)
        errors.add(field, "must be a valid calendar date") unless valid
      rescue Date::Error
        errors.add(field, "must be a valid calendar date")
      end
    end

    def plan_actor_present
      if planned_date_fields.any? { |field| will_save_change_to_attribute?(field) } && !(plan_actor || Current.user)
        errors.add(:base, "A team member is required to change planned dates")
      end
    end

    def record_plan_changes
      planned_date_fields.each do |field|
        next unless saved_change_to_attribute?(field)
        previous, current = saved_change_to_attribute(field)
        date_changes.create!(project: is_a?(Project) ? self : project, user: plan_actor || Current.user,
          field: field, from_date: previous, to_date: current)
      end
    end
end
