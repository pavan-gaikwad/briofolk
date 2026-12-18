# @impl COLLABORATIVE_MENTIONS.identity
# @impl GUEST_COLLABORATION.sharing
# @impl GUEST_COLLABORATION.review
# @impl GUEST_COLLABORATION.conversations
module CollaborationActions
  extend ActiveSupport::Concern
  included do
    rescue_from ActiveRecord::RecordInvalid, Artifact::Invalid do |error|
      @failed_record = error.record if error.is_a?(ActiveRecord::RecordInvalid) && error.record.is_a?(Mentionable)
      @error_message = error.message
      if request.format.json?
        render json: { error: @error_message }, status: :unprocessable_entity
      else
        render "shared/collaboration_error", status: :unprocessable_entity
      end
    end
    rescue_from IOError, SystemCallError do
      @error_message = "The file could not be stored. Your work was not submitted. Please try again."
      if request.format.json?
        render json: { error: @error_message }, status: :unprocessable_entity
      else
        render "shared/collaboration_error", status: :unprocessable_entity
      end
    end
  end

  private
    def render_chat_reply(message)
      render json: { html: render_to_string(partial: "conversations/message", formats: [ :html ], locals: { message: message }) }
    end

    def render_chat_updates(conversation)
      messages = conversation.messages.where("id > ?", params[:after_id].to_s.to_i).includes(:user, :artifacts, engagement: :person).order(:id).limit(100)
      render partial: "conversations/message", collection: messages, formats: [ :html ]
    end

    def save_project_artifacts!(artifacts)
      raise Artifact::Invalid, "Choose a file or an HTTPS link" if artifacts.empty?
      shared = ActiveModel::Type::Boolean.new.cast(params[:visible_to_clients]) == true
      @studio.lock! if shared
      raise Artifact::Invalid, "Client visibility is not enabled for this studio" if shared && !@studio.client_item_visibility_enabled?
      artifacts.each { |artifact| artifact.update!(owner: @project, visible_to_clients: shared) }
    end

    def with_artifacts
      artifacts = Artifact.prepare!(files: params[:files], links: params[:links])
      begin
        Artifact.transaction(requires_new: true) { yield artifacts }
      rescue StandardError
        Artifact.cleanup(artifacts)
        raise
      end
    end

    def post_message(conversation, author)
      with_artifacts do |artifacts|
        # Commit messages in order so an incremental chat feed cannot skip a concurrent send.
        conversation.with_lock do
          attributes = author.merge(body: params[:body], artifacts: artifacts, mention_ids: params[:mention_ids])
          attributes[:mention_references] = params[:mention_references] if params.key?(:mention_references)
          conversation.messages.create!(attributes)
        end
      end
    end
end
