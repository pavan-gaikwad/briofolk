# @impl REUSABLE_WORK.library
# @impl REUSABLE_WORK.nesting
# @impl REUSABLE_WORK.starters
class TemplatesController < ApplicationController
  include StudioAccess
  before_action :set_template, only: %i[edit update]

  def index
    @templates = Template.available_to(@studio).order(:category, :name)
  end

  def new
    @template = if params[:project_id].present?
      Template.capture(@studio.projects.visible_to(Current.user).find(params[:project_id]))
    else
      @studio.templates.new(category: "Studio", structure: { "phases" => [], "milestones" => [], "deliverables" => [] })
    end
  end

  def create
    @template = @studio.templates.new(key: SecureRandom.uuid)
    save_template(:new)
  end

  def edit
  end

  def update
    save_template(:edit)
  rescue ActiveRecord::StaleObjectError
    @template.errors.add(:base, "Someone edited this template. Reload before saving again.")
    render :edit, status: :unprocessable_entity
  end

  private
    def set_template
      @template = public_find(@studio.templates, :id)
    end

    def save_template(view)
      @template.assign_attributes(params.expect(template: [ :name, :category, :description, :lock_version, *Template::LISTS.map { |kind| "#{kind}_text" } ]))
      # @impl REUSABLE_WORK.layout
      @template.structure["layout"] = JSON.parse(params[:layout_json]) if params[:layout_json].present?
      @template.structure["children"] = child_recipe_params
      Template.transaction do
        @studio.lock!
        @template.validate!
        @template.expansion!(@studio, path: [ @template.id ].compact)
        @template.save!
      end
      redirect_to studio_templates_path(@studio), notice: "Template saved. Existing projects stay unchanged."
    rescue ActiveRecord::RecordInvalid, ArgumentError, JSON::ParserError => error
      @template.errors.add(:base, error.message) if @template.errors.empty?
      render view, status: :unprocessable_entity
    end

    def child_recipe_params
      TemplateRecipes.parse(params[:children], studio: @studio)
    end
end
