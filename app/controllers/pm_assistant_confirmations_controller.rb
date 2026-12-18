# @impl PM_ASSISTANT.policy
class PmAssistantConfirmationsController < ApplicationController
  include PmAssistantAccess
  before_action :load_thread

  def create
    result = PmAgent::Runner.new.confirm!(context: assistant_context, token: params[:token])
    render json: { ok: true, result: result, thread: thread_json, usage: usage }
  rescue PmAgent::Errors::RetryableError => error
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def destroy
    PmAgent::Runner.new.cancel_confirmation!(context: assistant_context, token: params[:token])
    render json: { ok: true, thread: thread_json }
  end
end
