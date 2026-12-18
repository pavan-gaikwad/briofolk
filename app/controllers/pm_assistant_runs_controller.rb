# @impl PM_ASSISTANT.stream
class PmAssistantRunsController < ApplicationController
  include PmAssistantAccess
  include ActionController::Live

  rate_limit to: 10, within: 1.minute, by: -> { Current.user&.id || request.remote_ip },
    with: -> { render json: { error: "Rate limit exceeded. Try again in a minute." }, status: :too_many_requests }

  def create
    @thread = public_find(personal_threads, :thread_id) if params.key?(:thread_id)
    prompt = params[:prompt]
    unless prompt.is_a?(String) && prompt.present? && prompt.length <= PmAgent::Runner::MAX_PROMPT_LENGTH
      return render json: { error: "Enter a prompt of 1 to 4000 characters" }, status: :unprocessable_entity
    end
    check_quota
    return if performed?

    @thread ||= personal_threads.create!(title: prompt.first(140))
    focus = params[:focus].permit(:project_id, :task_id, :board_post_id) if params[:focus].is_a?(ActionController::Parameters)
    context = assistant_context(focus: focus, modality: params[:modality])
    stream_turn(context, prompt)
  end

  private
    def stream_turn(context, prompt)
      response.headers.merge!("Content-Type" => "text/event-stream", "Cache-Control" => "no-cache",
        "X-Accel-Buffering" => "no", "Last-Modified" => Time.current.httpdate)
      write_event("thread", @thread.slice(:public_id, :title))
      terminal = nil
      begin
        PmAgent::Runner.new.call(context: context, prompt: prompt, on_event: lambda do |event, data|
          if %w[done error].include?(event)
            terminal = [ event, data ]
          else
            write_event(event, data)
          end
        end)
      rescue PmAgent::Runner::QuotaExceededError, PmAgent::Errors::TerminalError => error
        terminal = [ "error", { message: error.message } ]
      rescue IOError
        raise
      rescue StandardError => error
        Rails.error.report(error)
        terminal = [ "error", { message: "Assistant turn failed" } ] unless terminal&.first == "error"
      end
      event, data = terminal
      write_event(event, data.merge(usage: usage))
    rescue IOError
      # The runner has already saved any partial turn.
    ensure
      response.stream.close
    end

    def write_event(event, data)
      response.stream.write("event: #{event}\ndata: #{data.to_json}\n\n")
    rescue ActionController::Live::ClientDisconnected => error
      raise IOError, error.message
    end
end
