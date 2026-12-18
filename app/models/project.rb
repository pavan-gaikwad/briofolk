# @impl PROJECT_WORK.mission
# @impl PROJECT_WORK.hierarchy
# @impl PROJECT_WORK.home
# @impl STUDIO_CLIENTS.project
# @impl PRIVATE_PROJECTS.create
# @impl PRIVATE_PROJECTS.access
# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.identity
# @impl COLLABORATIVE_MENTIONS.audience
class Project < ApplicationRecord
  has_many :pm_assistant_threads, dependent: :nullify

  # @impl STUDIO_FOUNDATION.shell
  has_many :project_preferences, dependent: :destroy
  def project = self
  include Mentionable
  def mention_fields = %w[title mission done_when_text] + context.fetch("fields", []).map { |label| "context:#{label}" }

  def mention_text(field)
    field.start_with?("context:") ? context.fetch("values", {}).fetch(field.delete_prefix("context:"), "") : super
  end

  def raw_mention_text(field)
    field == "done_when_text" && defined?(@raw_done_when) ? @raw_done_when : super
  end
  include PublicId
  include PlannedDates
  def public_label = title
  ICONS = { "folders" => "Folder", "music" => "Music", "microphone" => "Audio", "film-slate" => "Film",
    "video" => "Video", "camera" => "Photo", "palette" => "Design", "globe" => "Web",
    "code" => "App & Code", "megaphone" => "Campaign", "file-text" => "Writing", "sparkle" => "Brand" }.freeze

  def icon = context["icon"]

  def icon=(value)
    self.context = context.merge("icon" => value.presence)
  end

  def icon_name = icon.presence || default_icon_name

  def default_icon_name
    case template&.key
    when "song", "album", "live-show" then "music"
    when "podcast" then "microphone"
    when "music-video", "short-film", "documentary" then "film-slate"
    when "youtube", "video" then "video"
    when "photoshoot" then "camera"
    when "website", "web-build" then "globe"
    when "indie-app", "small-game" then "code"
    when "brand-identity" then "sparkle"
    when "content-sprint" then "file-text"
    when "retainer" then "folders"
    when "campaign", "paid-media" then "megaphone"
    else
      { "Music" => "music", "Audio" => "microphone", "Film" => "film-slate", "Video" => "video",
        "Photography" => "camera", "Digital" => "code", "Design" => "palette", "Writing" => "file-text",
        "Brand" => "sparkle", "Client work" => "megaphone", "Agency" => "megaphone" }.fetch(template&.category, "folders")
    end
  end

  validates :icon, inclusion: { in: ICONS.keys }, allow_blank: true
  STATUSES = %w[active on_hold complete archived].freeze
  VISIBILITIES = %w[studio private].freeze
  belongs_to :studio
  belongs_to :client, optional: true
  belongs_to :template, optional: true
  belongs_to :parent, class_name: "Project", optional: true
  has_many :children, class_name: "Project", foreign_key: :parent_id, dependent: :restrict_with_error
  has_many :money_entries, dependent: :restrict_with_error
  has_many :engagements, dependent: :restrict_with_error
  has_many :engagement_projects, dependent: :restrict_with_error
  has_many :shared_engagements, through: :engagement_projects, source: :engagement
  has_many :comments, dependent: :destroy
  has_many :artifacts, as: :owner, dependent: :restrict_with_error
  has_many :conversations, dependent: :restrict_with_error
  has_many :board_posts, dependent: :restrict_with_error
  has_many :decisions, dependent: :restrict_with_error
  has_many :phases, -> { order(:position, :id) }, dependent: :restrict_with_error
  has_many :tasks, -> { order(:position, :id) }, dependent: :restrict_with_error
  has_many :milestones, dependent: :restrict_with_error
  has_many :deliverables, dependent: :restrict_with_error
  has_many :plan_changes, dependent: :restrict_with_error
  has_many :project_memberships, dependent: :destroy
  has_many :members, through: :project_memberships, source: :user
  attr_accessor :invited_member_ids
  attr_readonly :studio_id
  scope :visible_to, ->(user) {
    where("projects.visibility = 'studio' OR projects.id IN (SELECT project_id FROM project_memberships WHERE user_id = ?)", user.id)
  }
  validates :title, presence: true, length: { maximum: 140 }
  validates :mission, length: { maximum: 4000 }
  validates :status, inclusion: { in: STATUSES }
  validates :visibility, inclusion: { in: VISIBILITIES }
  before_validation :inherit_private_parent, on: :create
  before_validation :lock_hierarchy
  after_create :grant_private_members
  validate :visibility_locked, on: :update
  validate :parent_change_allowed, on: :update
  validate :honored_member_list, on: :create
  validate :valid_parent
  validate :valid_template
  validate :valid_client
  validate :valid_criteria
  validate do
    raw = budget_amount_before_type_cast
    errors.add(:budget_amount, "must be a nonnegative amount with up to two decimal places") if raw.present? && !MoneyEntry.valid_amount?(raw)
  end

  # @impl PROJECT_WORK.layout
  LAYOUT_TABS = %w[home tasks board money people conversations decisions files].freeze
  LAYOUT_CARDS = %w[mission tasks overdue people files conversations money decisions subprojects activity].freeze

  def self.default_layout
    { "tabs" => %w[home tasks board conversations files decisions money people].map { |key| { "key" => key, "visible" => %w[home tasks board conversations files].include?(key) } },
      "cards" => %w[tasks conversations files overdue people activity mission money decisions subprojects].map { |key| { "key" => key, "visible" => %w[tasks conversations files overdue activity].include?(key), "span" => %w[files activity mission].include?(key) ? "full" : "default" } } }
  end

  def self.valid_layout?(value)
    return false unless value.is_a?(Hash) && value.keys.sort == %w[cards tabs]
    { "tabs" => LAYOUT_TABS, "cards" => LAYOUT_CARDS }.all? do |kind, keys|
      rows = value[kind]
      next false unless rows.is_a?(Array)
      keys = keys - [ "board" ] if kind == "tabs" && rows.size == LAYOUT_TABS.size - 1
      rows.all? { |row|
        row.is_a?(Hash) && row.keys.sort == (kind == "cards" ? %w[key span visible] : %w[key visible]) &&
          keys.include?(row["key"]) && [ true, false ].include?(row["visible"]) &&
          (kind != "cards" || %w[default full].include?(row["span"]))
      } && rows.map { |row| row["key"] }.sort == keys.sort
    end && value["tabs"].first == { "key" => "home", "visible" => true }
  end

  def layout
    saved = context["layout"] || self.class.default_layout
    tabs = saved.fetch("tabs")
    return saved if tabs.any? { |row| row["key"] == "board" }

    after_tasks = tabs.index { |row| row["key"] == "tasks" } + 1
    saved.merge("tabs" => tabs.dup.insert(after_tasks, { "key" => "board", "visible" => true }))
  end

  validate do
    errors.add(:context, "layout must contain only valid tabs and cards") if context.key?("layout") && !self.class.valid_layout?(context["layout"])
  end

  def private?
    visibility == "private"
  end

  def visible_to?(user)
    return false unless user
    visibility == "studio" || project_memberships.exists?(user_id: user.id)
  end

  def member_list_honored?
    private? && !parent&.private?
  end

  def assignable_people
    studio.people.where(user_id: studio.memberships.select(:user_id))
      .or(studio.people.where(id: Engagement.for_projects([ id ]).select(:person_id))).order(:name)
  end

  # ponytail: load one project's home cards; paginate if a project reaches thousands of items.
  def home_tasks
    tasks.unfinished
      .reorder(Arel.sql("target_on ASC NULLS LAST, CASE status WHEN 'in_progress' THEN 0 ELSE 1 END"), :title, :id)
      .to_a
  end

  def home_overdue(today)
    (phases.where.not(status: "complete").to_a + milestones.where(actual_on: nil).to_a +
      deliverables.where.not(status: "approved").to_a + tasks.unfinished.to_a)
      .select { |item| item.target_on && item.target_on < today }
      .sort_by { |item| [ item.target_on, item.title ] }
  end

  def done_when_text
    done_when.map { |item| item["text"] }.join("\n")
  end

  def done_when_text=(text)
    @raw_done_when = text.to_s
    self.done_when = text.to_s.lines.map(&:strip).reject(&:blank?).map do |label|
      done_when.find { |item| item["text"] == label } || { "id" => SecureRandom.uuid, "text" => label, "done" => false }
    end
  end

  # @impl MONEY_TRACKING.rollups
  def money_scope_ids(include_children: false)
    return [ id ] unless include_children
    sql = self.class.sanitize_sql_array([ "WITH RECURSIVE contained AS (SELECT id FROM projects WHERE id = ? AND studio_id = ? UNION SELECT p.id FROM projects p JOIN contained c ON p.parent_id = c.id WHERE p.studio_id = ?) SELECT id FROM contained", id, studio_id, studio_id ])
    self.class.connection.select_values(sql).map(&:to_i)
  end

  # @impl REUSABLE_WORK.context
  def tags_text
    tags.join(", ")
  end

  def tags_text=(text)
    self.tags = text.to_s.split(",").map(&:strip).reject(&:blank?)
  end

  validate :valid_context

  private
    def normalize_mention_body
      refs = mention_references
      if defined?(@raw_done_when)
        raw_offset = 0
        saved_offset = 0
        @raw_done_when.lines.each do |line|
          length = line.encode("UTF-16LE").bytesize / 2
          trim = line[/\A\s*/].encode("UTF-16LE").bytesize / 2
          refs = refs.map do |ref|
            if ref["field"] == "done_when_text" && ref["start"] >= raw_offset && ref["start"] < raw_offset + length
              ref.merge("start" => ref["start"] - raw_offset - trim + saved_offset, "end" => ref["end"] - raw_offset - trim + saved_offset)
            else
              ref
            end
          end
          raw_offset += length
          saved_offset += line.strip.encode("UTF-16LE").bytesize / 2 + 1 if line.strip.present?
        end
      end
      @mention_references = refs
      @raw_done_when = done_when_text if defined?(@raw_done_when)
      super
    end
    def inherit_private_parent
      self.visibility = "private" if parent&.private?
      self.visibility = "studio" if visibility.blank?
    end

    def honored_member_list
      return unless member_list_honored? && Array(invited_member_ids).size > 100
      errors.add(:base, "Invite at most 100 members")
    end

    def grant_private_members
      return unless private?
      ids = if parent&.private?
        parent.project_memberships.pluck(:user_id)
      else
        submitted = Array(invited_member_ids).map { |id| id.to_s.strip }.reject(&:blank?).uniq
        studio.memberships.where(user_id: submitted).pluck(:user_id)
      end
      ids << plan_actor.id if plan_actor && !parent&.private?
      ids.uniq.each { |user_id| project_memberships.create!(user_id: user_id) }
    end

    def visibility_locked
      errors.add(:visibility, "is chosen when the project is created") if will_save_change_to_visibility?
    end

    def parent_change_allowed
      return unless will_save_change_to_parent_id?
      errors.add(:parent, "cannot change the privacy boundary") if private? || parent&.private?
    end

    def valid_context
      errors.add(:tags, "must be up to 10 distinct tags of at most 40 characters") unless tags.is_a?(Array) && tags.size <= 10 && tags.uniq.size == tags.size && tags.all? { |tag| tag.is_a?(String) && tag.present? && tag.length <= 40 }
      errors.add(:release_managed_by_parent, "requires a parent project") if release_managed_by_parent? && parent.nil?
      values = context.fetch("values", {})
      errors.add(:context, "must contain only defined text fields of at most 2000 characters") unless values.is_a?(Hash) && (values.keys - context.fetch("fields", [])).empty? && values.values.all? { |value| value.is_a?(String) && value.length <= 2000 }
    end

    def lock_hierarchy
      # Serialize hierarchy changes per studio to prevent concurrent parent cycles.
      studio.lock! if studio&.persisted? && (new_record? || will_save_change_to_parent_id?)
    end

    def valid_parent
      return unless parent_id
      seen = [ id ].compact
      cursor = Project.find_by(id: parent_id)
      while cursor
        if cursor.studio_id != studio_id || seen.include?(cursor.id)
          errors.add(:parent, "must be in this studio and cannot create a cycle")
          break
        end
        seen << cursor.id
        cursor = Project.find_by(id: cursor.parent_id)
      end
      errors.add(:parent, "must exist") unless Project.exists?(parent_id)
    end

    def valid_template
      errors.add(:template, "is not available to this studio") if template&.studio_id && template.studio_id != studio_id
    end

    def valid_client
      return unless client
      errors.add(:client, "must belong to this studio") if client.studio_id != studio_id
      errors.add(:client, "is archived") if client.archived? && (new_record? || will_save_change_to_client_id?)
    end

    def valid_criteria
      labels = done_when.map { |item| item["text"] }
      if labels.size > 20 || labels.uniq.size != labels.size || labels.any? { |label| label.blank? || label.length > 200 }
        errors.add(:done_when, "must contain up to 20 distinct criteria of at most 200 characters")
      end
    end
end
