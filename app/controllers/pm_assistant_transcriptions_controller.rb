# @impl PM_ASSISTANT.voice
class PmAssistantTranscriptionsController < ApplicationController
  include PmAssistantAccess

  rate_limit to: 15, within: 1.minute, by: -> { Current.user&.id || request.remote_ip },
    with: -> { render json: { error: "Too many voice requests. Try again in a minute." }, status: :too_many_requests }
  before_action :check_quota

  def create
    render json: PmAgent.transcriber_factory.call.call(params[:audio])
  rescue PmAgent::Transcriber::InvalidAudioError, PmAgent::Transcriber::EmptyTranscriptError => error
    render json: { error: error.message }, status: :unprocessable_entity
  rescue PmAgent::Http::Error, Timeout::Error, IOError, SocketError, SystemCallError
    render json: { error: "Voice transcription failed" }, status: :bad_gateway
  end
end
