# @impl COLLABORATIVE_MENTIONS.compose
# @impl COLLABORATIVE_MENTIONS.audience
# @impl GUEST_COLLABORATION.conversations
class DecisionsController < ApplicationController
  include ProjectAccess
  before_action :set_decision, only: %i[show update override archive restore comment]

  def index
    @status = params[:status].presence || "active"
    raise ActiveRecord::RecordNotFound unless %w[active archived superseded all].include?(@status)
    @decisions = @project.decisions.includes(:user, :engagement, :superseded_by).order(updated_at: :desc, id: :desc)
    @decisions = @decisions.where(status: @status) unless @status == "all"
    @query = params[:q].to_s.first(200)
    @decisions = @decisions.where("statement ILIKE ?", "%#{Decision.sanitize_sql_like(@query)}%") if @query.present?
  end

  def new
    @decision = @project.decisions.new
  end

  def create
    @decision = @project.decisions.new(params.expect(decision: [ :statement, :mention_references ]))
    @decision.user = Current.user
    if @decision.save
      redirect_to [ @studio, @project, @decision ], notice: "Decision added."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
  end

  def update
    change_decision("updated")
  end

  def override
    change_decision("superseded")
  end

  def archive
    change_decision("archived")
  end

  def restore
    change_decision("restored")
  end

  def comment
    @comment = @decision.comments.new(params.expect(comment: [ :body, :mention_references ]))
    @comment.project = @project
    @comment.user = Current.user
    if @comment.save
      redirect_to studio_project_decision_path(@studio, @project, @decision, anchor: "comment-#{@comment.id}"), status: :see_other
    else
      render :show, status: :unprocessable_entity
    end
  end

  private
    def set_decision
      @decision = public_find(@project.decisions, :id)
    end

    def change_decision(action)
      @draft_statement = params[:statement]
      @reason = params[:reason]
      @decision.with_lock do
        raise ActiveRecord::StaleObjectError.new(@decision, "update") unless params[:lock_version].to_s == @decision.lock_version.to_s
        expected = action == "restored" ? "archived" : "active"
        unless @decision.status == expected
          @decision.errors.add(:base, "This decision is #{@decision.status}. Reload to see its current state.")
          raise ActiveRecord::RecordInvalid, @decision
        end
        previous = @decision.statement
        case action
        when "updated"
          @decision.statement = @draft_statement
          @decision.mention_references = params[:mention_references] if params.key?(:mention_references)
        when "superseded"
          replacement = @project.decisions.create!(statement: @draft_statement, mention_references: params[:mention_references] || "[]", user: Current.user)
          @decision.superseded_by = replacement
          @decision.status = "superseded"
        when "archived" then @decision.status = "archived"
        when "restored" then @decision.status = "active"
        end
        @decision.save!
        @decision.decision_changes.create!(user: Current.user, action: action, previous_statement: previous,
          statement: replacement&.statement || @decision.statement, body: @reason, mention_references: params[:reason_mentions] || "[]")
      end
      redirect_to [ @studio, @project, @decision ], notice: "Decision #{action}."
    rescue ActiveRecord::RecordInvalid => error
      @error = error.record.errors.full_messages.to_sentence
      @decision.reload
      @statement_input = Decision.new(project: @project, statement: @draft_statement, mention_references: params[:mention_references] || "[]")
      render :show, status: :unprocessable_entity
    rescue ActiveRecord::StaleObjectError
      @error = "Someone changed this decision. Review the latest version before trying again."
      @decision.reload
      render :show, status: :conflict
    end
end
