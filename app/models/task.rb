class Task < ApplicationRecord
  include PublicId
  # @impl PROJECT_WORK.structure
  default_scope { where(deleted_at: nil) }
  def public_label = title
  has_many :subtasks, -> { order(:position, :id) }, dependent: :destroy
  has_many :task_reads, dependent: :destroy
  has_many :artifacts, as: :owner, dependent: :destroy
  validates :description, length: { maximum: 10000 }
  has_many :comments, as: :commentable, dependent: :destroy
  include PhaseScoped
  include Mentionable
  before_validation :assign_first_title_mention, if: -> { new_record? && errors.empty? }

  after_validation do
    self.assignee_id = @manual_assignee_id if new_record? && errors.any? && defined?(@manual_assignee_id)
  end

  validate on: :create do
    errors.add(:visible_to_clients, "is not enabled for this studio") if visible_to_clients? && !project&.studio&.client_item_visibility_enabled?
  end
  validate on: :update do
    errors.add(:visible_to_clients, "cannot be changed after creation") if will_save_change_to_visible_to_clients?
  end

  def mention_studio = project&.studio
  def mention_fields = %w[title description]

  # @impl COLLABORATIVE_MENTIONS.assignment
  def assign_first_title_mention
    @manual_assignee_id = assignee_id
    titles = mention_references.select { |ref| ref["field"] == "title" }.sort_by { |ref| ref["start"] }
    if titles.any? { |ref| !mentionable_people.exists?(id: ref["person_id"]) || !project.assignable_people.exists?(id: ref["person_id"]) }
      errors.add(:base, "MENTION_UNASSIGNABLE: Mentioned person cannot be assigned")
    elsif titles.any?
      self.assignee_id = titles.first["person_id"]
    end
  end

  private def normalize_mention_body
    return unless title
    offset = title[/\A\s*/].encode("UTF-16LE").bytesize / 2
    @mention_references = mention_references.map { |ref| ref["field"] == "title" ? ref.merge("start" => ref["start"] - offset, "end" => ref["end"] - offset) : ref }
    self.title = title.strip
  end

  # @impl COLLABORATIVE_MENTIONS.inbox
  # @impl REPEAT_COLLABORATION.notifications
  after_save { Notification.publish(self) if saved_change_to_assignee_id? && assignee_id && !(previously_new_record? && mention_occurrences.exists?(person_id: assignee_id)) }
  # @impl PROJECT_WORK.structure
  before_save do
    actor = plan_actor || Current.user
    if actor
      self.created_by_id ||= actor.id if new_record?
      self.assigned_by_id = assignee_id.present? ? actor.id : nil if will_save_change_to_assignee_id?
      self.assigned_by_id ||= actor.id if new_record? && assignee_id.present?
    end
  end
  belongs_to :assignee, class_name: "Person", optional: true
  validate do
    if assignee_id && (new_record? || will_save_change_to_assignee_id?) && !project.assignable_people.exists?(id: assignee_id)
      errors.add(:assignee, "must be a core member or a person in this project")
    end
  end
  STATUS_LABELS = { "todo" => "Open", "in_progress" => "In progress", "done" => "Done", "not_doing" => "Not doing" }.freeze
  STATUSES = STATUS_LABELS.keys.freeze
  CLOSED_STATUSES = %w[done not_doing].freeze
  scope :unfinished, -> { where.not(status: CLOSED_STATUSES) }
  validates :status, inclusion: { in: STATUSES }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  def self.subtask_summaries_for(tasks)
    summaries = tasks.to_h { |task| [ task.id, { total: 0, done: 0 } ] }
    Subtask.where(task_id: summaries.keys).group(:task_id, :done).count.each do |(id, done), count|
      summaries[id][:total] += count
      summaries[id][:done] = count if done
    end
    summaries
  end

  def self.comment_summaries_for(tasks, user)
    ids = tasks.map(&:id).uniq
    summaries = Hash.new { |hash, id| hash[id] = { total: 0, unread: 0 } }
    return summaries if ids.empty?
    reads = TaskRead.where(user_id: user.id, task_id: ids).pluck(:task_id, :last_read_at).to_h
    Comment.where(commentable_type: "Task", commentable_id: ids).pluck(:commentable_id, :user_id, :created_at).each do |id, author_id, created_at|
      summaries[id][:total] += 1
      summaries[id][:unread] += 1 if author_id != user.id && (reads[id].nil? || created_at > reads[id])
    end
    summaries
  end

  def move_to!(phase:, before_id:, version:)
    project.with_lock do
      reload
      raise ActiveRecord::StaleObjectError.new(self, "move") unless lock_version.to_s == version.to_s
      raise ActiveRecord::RecordNotFound if phase && phase.project_id != project_id
      # ponytail: renumber one project; fractional positions if projects reach thousands of tasks.
      siblings = project.tasks.where.not(id: id).to_a
      index = before_id.present? ? siblings.index { |task| task.id.to_s == before_id.to_s } : siblings.size
      raise ActiveRecord::RecordNotFound unless index
      if before_id.present? && (siblings[index].phase_id != phase&.id || siblings[index].target_on != target_on)
        raise ActiveRecord::RecordNotFound
      end
      self.phase = phase
      siblings.insert(index, self).each_with_index do |task, position|
        task.position = position
        task.save! if task.changed?
      end
      project.touch
    end
  end
end
