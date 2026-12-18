# @impl COLLABORATIVE_MENTIONS.identity
# @impl GUEST_COLLABORATION.conversations
class ConversationsController < ApplicationController
  include ProjectAccess
  include CollaborationActions
  before_action :set_conversation, only: %i[show messages message decision]

  def index
    @conversation = Conversation.group_for(@project)
    @conversations = @project.conversations.includes(engagement: :person).order(:created_at)
  end

  def create
    conversation = @project.conversations.create!(title: params[:title], mention_references: params[:mention_references] || "[]")
    redirect_to [ @studio, @project, conversation ]
  end

  def show
    redirect_to studio_project_conversations_path(@studio, @project) if @conversation.project_chat?
  end

  def messages
    render_chat_updates(@conversation)
  end

  def message
    message = post_message(@conversation, user: Current.user)
    return render_chat_reply(message) if request.format.json?
    redirect_to(params[:return_to] == "project_home" ? studio_project_path(@studio, @project) : studio_project_conversation_path(@studio, @project, @conversation), notice: "Message added.")
  end

  def decision
    message = @conversation.messages.find(params[:message_id])
    message.with_lock do
      @project.decisions.find_or_create_by!(source: message) do |decision|
        decision.statement = params[:statement]
        decision.mention_references = params[:mention_references] || "[]"
        decision.user = Current.user
      end
    end
    redirect_to studio_project_decisions_path(@studio, @project), notice: "Decision captured."
  end

  private
    def set_conversation
      @conversation = public_find(@project.conversations, :id)
    end
end
