# @impl REUSABLE_WORK.layout
# @impl COLLABORATIVE_MENTIONS.identity
# @impl PROJECT_WORK.templates
# @impl REUSABLE_WORK.library
# @impl REUSABLE_WORK.nesting
# @impl REUSABLE_WORK.context
class Template < ApplicationRecord
  include PublicId
  def public_label = name
  LISTS = %w[phases milestones deliverables tasks roles prompts fields budgets release_phases].freeze
  belongs_to :studio, optional: true
  scope :available_to, ->(studio) { where(studio_id: [ nil, studio.id ]) }
  attr_readonly :studio_id, :key
  validates :name, :key, :category, presence: true, length: { maximum: 140 }
  validates :description, length: { maximum: 2000 }
  before_validation { studio.lock! if studio&.persisted? }
  validate :valid_structure

  LISTS.each do |kind|
    define_method("#{kind}_text") { Array(structure[kind]).join("\n") }
    define_method("#{kind}_text=") { |text| self.structure = structure.merge(kind => text.to_s.lines.map(&:strip).reject(&:blank?)) }
  end

  def child_recipes
    structure.fetch("children", [])
  end

  def self.capture(project)
    lists = %w[phases milestones deliverables tasks].to_h { |kind| [ kind, project.public_send(kind).map(&:title) ] }
    lists.merge!(project.context.slice("roles", "prompts", "fields", "budgets", "release_phases", "layout"))
    project.studio.templates.new(name: "#{project.title} process".truncate(140), category: project.template&.category || "Studio", key: SecureRandom.uuid, structure: lists)
  end

  def instantiate(studio:, attributes:, phase_names:, actor:, children: nil, phase_mentions: nil, child_mentions: {})
    project = studio.projects.new(attributes.merge(template: self))
    project.plan_actor = actor
    transaction do
      studio.lock!
      reload if persisted?
      validate!
      candidate = dup
      candidate.structure = structure.merge("phases" => phase_names.to_s.lines.map(&:strip).reject(&:blank?))
      candidate.structure["children"] = children unless children.nil?
      candidate.validate!
      candidate.expansion!(studio, path: [ id ])
      phase_lines = Mention.lines(Phase.new(project: project), phase_names.to_s, phase_mentions)
      populate!(project, candidate.structure, actor, studio, phase_lines: phase_lines, child_mentions: child_mentions)
    end
    project
  rescue ActiveRecord::RecordInvalid, ArgumentError => error
    project.errors.add(:base, error.message)
    project
  end

  def expansion!(studio, path: [], depth: 0)
    raise ArgumentError, "Child recipes exceed three descendant levels" if depth > 3
    total = 1
    child_recipes.each do |recipe|
      next if recipe["count"].zero?
      child = Template.available_to(studio).find_by(id: recipe["template_id"])
      raise ArgumentError, "Child template is unavailable" unless child
      raise ArgumentError, "Child recipes cannot create a cycle" if path.include?(child.id)
      child.validate!
      total += recipe["count"] * child.expansion!(studio, path: path + [ child.id ], depth: depth + 1)
      raise ArgumentError, "Create at most 25 projects at once" if total > 25
    end
    total
  end

  # @impl REUSABLE_WORK.starters
  def self.install_starters!
    starters = {
      "retainer" => [ "Monthly Retainer", "Agency", [ "Kickoff & priorities", "Production", "Client review", "Reporting & wrap" ], [ "Monthly plan approved", "Month closed" ], [ "Monthly deliverables", "Performance recap" ] ],
      "brand-identity" => [ "Brand Identity", "Agency", [ "Discovery", "Strategy & moodboards", "Identity concepts", "Refinement", "Brand book & handoff" ], [ "Direction approved", "Final identity signed off" ], [ "Brand strategy deck", "Identity concepts", "Brand guidelines & asset kit" ] ],
      "web-build" => [ "Webflow / Shopify Build", "Agency", [ "Discovery & sitemap", "Wireframes", "Visual design", "Development", "QA & launch" ], [ "Design approved", "Staging signed off", "Site live" ], [ "Sitemap & wireframes", "Design mockups", "Staging site", "Launch checklist" ] ],
      "content-sprint" => [ "Content Sprint", "Agency", [ "Brief & calendar", "Drafting & design", "Client review", "Scheduling & publish" ], [ "Content calendar approved", "Batch scheduled" ], [ "Content calendar", "Creative & copy batch" ] ],
      "paid-media" => [ "Paid Media Campaign", "Agency", [ "Audit & setup", "Ad creative & copy", "Launch & QA", "Optimization", "Reporting" ], [ "Creative approved", "Campaign live" ], [ "Media plan", "Ad creative variations", "Campaign report" ] ],
      "blank" => [ "Blank project", "Your own process", [], [], [] ],
      "song" => [ "Song", "Music", %w[Writing Production Recording Mix Master], [ "Master approved" ], [ "Final master" ] ],
      "album" => [ "Album/EP", "Music", [ "Direction", "Sequencing", "Artwork", "Release" ], [ "Sequence approved", "Release ready" ], [ "Artwork", "Release package" ] ],
      "music-video" => [ "Music Video", "Film", [ "Treatment", "Pre-production", "Shoot", "Edit", "Release" ], [ "Picture locked" ], [ "Final video" ] ],
      "live-show" => [ "Live Show", "Music", [ "Planning", "Rehearsal", "Show", "Wrap" ], [ "Set ready" ], [ "Set list", "Technical rider" ] ],
      "youtube" => [ "YouTube Video", "Video", [ "Outline", "Shoot", "Edit", "Publish" ], [ "Edit approved" ], [ "Video", "Thumbnail" ] ],
      "short-film" => [ "Short Film", "Film", [ "Development", "Pre-production", "Production", "Post-production", "Release" ], [ "Picture locked" ], [ "Final film", "Press kit" ] ],
      "documentary" => [ "Documentary", "Film", [ "Research", "Access", "Production", "Story edit", "Finish", "Release" ], [ "Story approved" ], [ "Final documentary" ] ],
      "video" => [ "General Video Production", "Video", [ "Brief", "Pre-production", "Shoot", "Edit", "Delivery" ], [ "Client approval" ], [ "Final video" ] ],
      "indie-app" => [ "Indie App", "Digital", [ "Discovery", "Prototype", "Build", "Test", "Launch" ], [ "Release candidate ready" ], [ "Working app", "Release notes" ] ],
      "website" => [ "Website", "Digital", [ "Brief", "Content", "Design", "Build", "Launch" ], [ "Site approved" ], [ "Live website" ] ],
      "small-game" => [ "Small Game", "Digital", [ "Concept", "Prototype", "Production", "Playtest", "Launch" ], [ "Playable build approved" ], [ "Game build" ] ],
      "photoshoot" => [ "Photoshoot", "Photography", [ "Moodboard", "Preparation", "Shoot", "Selects", "Retouch" ], [ "Selects approved" ], [ "Final image set" ] ],
      "podcast" => [ "Podcast Episode", "Audio", [ "Research", "Record", "Edit", "Publish" ], [ "Episode approved" ], [ "Final audio", "Show notes" ] ],
      "campaign" => [ "Client Campaign", "Client work", [ "Brief", "Concept", "Production", "Approval", "Launch" ], [ "Client sign-off" ], [ "Campaign assets" ] ]
    }
    starters.each do |key, (name, category, phases, milestones, deliverables)|
      find_or_create_by!(key: key, studio_id: nil) do |template|
        template.assign_attributes(name: name, category: category, description: "A starting process for #{name.downcase}. Adapt it to the work.", structure: {
          "phases" => phases, "milestones" => milestones, "deliverables" => deliverables,
          "roles" => key == "blank" ? [] : [ "Creative lead", "Reviewer" ],
          "prompts" => key == "blank" ? [] : [ "Who is this for?", "What should the audience take away?" ],
          "fields" => key == "blank" ? [] : [ "Format", "Audience" ], "budgets" => key == "blank" ? [] : [ "Production" ],
          "release_phases" => phases & %w[Release Publish Launch],
          "children" => key == "album" ? [ { "template_id" => find_by!(key: "song", studio_id: nil).id, "count" => 3, "title" => "Song", "release_managed_by_parent" => true } ] : []
        })
      end
    end
  end

  private
    def populate!(project, shape, actor, studio, phase_lines: [], child_mentions: {})
      project.plan_actor = actor
      project.context = shape.slice("roles", "prompts", "fields", "budgets", "release_phases", "layout").merge(project.context.slice("icon")).merge("values" => {})
      project.save!
      phases = shape.fetch("phases", [])
      phases -= shape.fetch("release_phases", []) if project.release_managed_by_parent?
      phases.each_with_index { |title, position| project.phases.create!(title: title, position: position, mention_references: phase_lines.find { |line, _| line == title }&.last || []) }
      %w[milestones deliverables tasks].each { |kind| shape.fetch(kind, []).each { |title| project.public_send(kind).create!(title: title) } }
      shape.fetch("children", []).each_with_index do |recipe, recipe_index|
        next if recipe["count"].zero?
        child_template = Template.available_to(studio).find(recipe["template_id"])
        recipe["count"].times do |index|
          child = studio.projects.new(template: child_template, parent: project, title: "#{recipe['title']} #{index + 1}", release_managed_by_parent: recipe["release_managed_by_parent"])
          if (input = child_mentions[recipe_index])
            child.title = "#{input[:title].to_s.rstrip} #{index + 1}" if input[:title].present?
            child.mention_references = input[:references] || "[]"
          end
          populate!(child, child_template.structure, actor, studio)
        end
      end
    end

    def valid_structure
      valid = structure.is_a?(Hash) && %w[phases milestones deliverables].all? { |key| structure.key?(key) } && (structure.keys - (LISTS + [ "children", "layout" ])).empty? && LISTS.all? do |key|
        items = structure.fetch(key, [])
        items.is_a?(Array) && items.size <= 30 && items.all? { |title| title.is_a?(String) && title.strip.present? && title.length <= 140 } && items.uniq.size == items.size
      end
      valid &&= !structure.key?("layout") || Project.valid_layout?(structure["layout"])
      recipes = structure.is_a?(Hash) ? structure.fetch("children", []) : nil
      valid &&= recipes.is_a?(Array) && recipes.size <= 5 && recipes.all? do |row|
        row.is_a?(Hash) && (row.keys - %w[template_id count title release_managed_by_parent]).empty? && row["template_id"].is_a?(Integer) && row["count"].is_a?(Integer) && (0..10).cover?(row["count"]) && row["title"].is_a?(String) && row["title"].strip.present? && row["title"].length <= 130 && [ true, false ].include?(row["release_managed_by_parent"])
      end
      errors.add(:structure, "must contain bounded, distinct title lists and valid child recipes") unless valid
    end
end
