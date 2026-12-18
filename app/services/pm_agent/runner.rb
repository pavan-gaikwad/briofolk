# @impl PM_ASSISTANT.stream
# @impl PM_ASSISTANT.quota
require "timeout"

class PmAgent::Runner
  include PmAgent::Errors

  MAX_MODEL_REQUESTS = 12
  MAX_TOOL_CALLS = 25
  TOTAL_TURN_TIMEOUT = 90
  MAX_PROMPT_LENGTH = 4_000
  MAX_HISTORY_TURNS = 30

  class InvalidPromptError < ArgumentError; end
  class QuotaExceededError < StandardError; end
  class LimitError < StandardError; end

  def initialize(provider: PmAgent.provider_factory.call)
    @provider = provider
  end

  def call(context:, prompt:, modality: context.modality, on_event: nil)
    raise InvalidPromptError, "Enter a prompt of 1 to 4000 characters" unless prompt.is_a?(String) &&
      prompt.present? && prompt.length <= MAX_PROMPT_LENGTH
    Turn.new(context, prompt, modality, on_event, @provider).call
  end

  def self.verifier = Rails.application.message_verifier("pm-agent-confirmation")

  def confirm!(context:, token:, on_event: nil)
    thread = context.thread
    result = context.studio.with_lock do
      context.authorize!
      raise TerminalError unless context.studio.pm_assistant_available?
      payload = consume_card!(thread, token)

      # Consume even when the tool rejects a now-stale target. A new card needs fresh consent.
      begin
        name = payload.fetch("tool_name")
        output = PmAgent::ToolRegistry.execute(name, context: context, arguments: payload.fetch("arguments"), confirmed: true)
      rescue RetryableError, TerminalError => e
        next e
      end
      context.studio.pm_assistant_runs.create!(user: context.user, pm_assistant_thread: thread, status: "confirmed",
        model: PmAgent.model, tool_calls_count: 1)
      message = { role: "assistant", text: payload.fetch("summary"), tool_summaries: [ { name: name, result: output } ],
        created_at: Time.current, interrupted: false }
      thread.update!(display_messages: thread.display_messages + [ message ], last_active_at: Time.current,
        protocol_messages: thread.protocol_messages + [ { role: "assistant", content: "Confirmed #{name}: #{output.to_json}" } ])
      output
    end
    raise result if result.is_a?(StandardError)
    on_event&.call("tool_result", result)
    on_event&.call("mutations_applied", result) if result[:mutated]
    result
  end

  def cancel_confirmation!(context:, token:)
    context.authorize!
    consume_card!(context.thread, token)
  end

  private def consume_card!(thread, token)
    credential = self.class.verifier.verified(token, purpose: thread.public_id) if token.is_a?(String)
    thread.verify_and_consume_confirmation!(credential) || raise(TerminalError)
  end

  class Turn
    include PmAgent::Errors
    delegate :studio, :thread, :user, to: :@context

    def initialize(context, prompt, modality, callback, provider)
      @context, @prompt, @modality, @callback, @provider = context, prompt, modality, callback, provider
      @text, @summaries = +"", []
      @metrics = { requests_count: 0, tool_calls_count: 0, input_tokens: 0, cached_input_tokens: 0, output_tokens: 0 }
      @user_message = { role: "user", content: prompt }
      @protocol = [ @user_message ]
    end

    def call
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      run = studio.with_lock do
        @context.authorize!
        raise TerminalError unless studio.pm_assistant_available?
        raise QuotaExceededError, "Monthly turn limit reached" if PmAssistantRun.monthly_used_for(studio) >= studio.pm_assistant_monthly_limit
        studio.pm_assistant_runs.create!(user: user, pm_assistant_thread: thread, model: PmAgent.model, status: "running")
      end
      status = "failed"
      begin
        Timeout.timeout(TOTAL_TURN_TIMEOUT, LimitError, "Turn time limit reached") { converse }
        emit("done", text: @text)
        status = "completed"
      rescue IOError, Interrupt
        status = "cancelled"
        raise
      rescue StandardError => e
        emit("error", message: e.is_a?(LimitError) ? e.message : "Assistant turn failed")
        raise
      ensure
        persist(run, status, (1000 * (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)).round)
      end
      run
    end

    private
      def emit(event, payload) = @callback&.call(event, payload)

      def converse
        emit("status", status: "running")
        @tools = PmAgent::ToolRegistry.eager(context: @context)
        prefix = [ { role: "system", content: PmAgent::Prompts::SYSTEM },
          { role: "system", content: PmAgent::Prompts.session_context(@context, modality: @modality) } ]
        prefix.concat(capped(thread.reload.protocol_messages, MAX_HISTORY_TURNS - 1))
        focus = PmAgent::FocusLoader.call(@context)
        prefix << { role: "user", content: { focused_context: focus }.to_json } if focus

        loop do
          raise LimitError, "Model request limit reached" if @metrics[:requests_count] >= MAX_MODEL_REQUESTS
          @metrics[:requests_count] += 1
          active_names = @tools.pluck(:name)
          streamed = false
          delta = lambda do |fragment|
            streamed = true
            @text << fragment
            emit("text_delta", delta: fragment)
          end
          ActiveRecord::Base.connection_pool.release_connection
          response = @provider.call(input: prefix + @protocol, tools: @tools.dup, on_delta: delta)
          delta.call(response.text) if !streamed && response.text.present?
          response.usage.each { |key, amount| @metrics[key] += amount }
          @metrics[:model] = response.model
          @protocol.concat(response.output_items)
          if response.tool_calls.empty?
            @protocol << { role: "assistant", content: response.text } if response.output_items.empty? && response.text.present?
            return
          end
          response.tool_calls.each { |call| execute(call, active_names) }
        end
      rescue ConfirmationRequired => card
        token = PmAgent::Runner.verifier.generate(card.token, purpose: thread.public_id, expires_at: Time.iso8601(card.expires_at))
        @paused = true
        @summaries << { name: card.tool_name, pending: true, summary: card.summary }
        emit("confirmation_required", token: token, tool_name: card.tool_name, summary: card.summary,
          details: card.details, expires_at: card.expires_at)
      end

      def execute(call, active_names)
        raise LimitError, "Tool call limit reached" if @metrics[:tool_calls_count] >= MAX_TOOL_CALLS
        @metrics[:tool_calls_count] += 1
        name = call.fetch("name")
        emit("tool_start", name: name)
        output = begin
          raise TerminalError unless active_names.include?(name)
          args = JSON.parse(call.fetch("arguments"))
          PmAgent::ToolRegistry.execute(name, context: @context, arguments: args)
        rescue JSON::ParserError, RetryableError => e
          { error: "retryable_error", message: e.is_a?(JSON::ParserError) ? "Invalid JSON arguments" : e.message }
        rescue TerminalError => e
          { error: "terminal_error", message: e.message }
        end
        @tools |= output[:tools] if name == "search_tools" && output[:tools]
        summary = { name: name, result: output.slice(:mutated, :items, :error, :message) }
        @summaries << summary
        @protocol << { type: "function_call_output", call_id: call.fetch("call_id"), output: output.to_json }
        emit("tool_result", summary)
        emit("mutations_applied", summary) if output[:mutated]
      end

      def capped(messages, limit)
        starts = messages.each_index.select { |index| messages[index]["role"] == "user" }
        starts.size > limit ? messages.drop(starts[-limit]) : messages
      end

      def persist(run, status, duration)
        interrupted = status != "completed"
        # Pending or interrupted batches can contain unanswered function calls. Replay their facts as prose.
        if interrupted || @paused
          @protocol = [ @user_message, { role: "assistant", content: [ @text, @summaries.to_json ].join("\n") } ]
        end
        now = Time.current
        thread.with_lock do
          display = [ { role: "user", text: @prompt, created_at: now }, { role: "assistant", text: @text,
            tool_summaries: @summaries, created_at: now, interrupted: interrupted } ]
          thread.update!(title: thread.title.presence || @prompt.first(140), display_messages: thread.display_messages + display,
            protocol_messages: capped(thread.protocol_messages + @protocol.map(&:stringify_keys), MAX_HISTORY_TURNS), last_active_at: now)
          run.update!(**@metrics, status: status, duration_ms: duration)
        end
      end
  end
end
