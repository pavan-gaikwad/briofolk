class PmAgent::Providers::OpenaiResponses
  include PmAgent::Http

  Response = Struct.new(:text, :tool_calls, :output_items, :usage, :model, keyword_init: true)

  def initialize(http_requester: nil)
    @http_requester = http_requester || method(:request_http)
  end

  def call(input:, tools:, on_delta: nil)
    model = PmAgent.model
    payload = { model: model, prompt_cache_key: "briofolk-pm-agent-v1", stream: true, input: input, tools: tools }
    payload[:reasoning] = { effort: "low" } if model.match?(/\A(gpt-5|o\d)/i)
    text = +""
    items = []
    completed = nil
    post("responses", "application/json", payload.to_json) do |response|
      each_event(response) do |event|
        case event["type"]
        when "response.output_text.delta"
          delta = event.fetch("delta")
          text << delta
          on_delta&.call(delta)
        when "response.output_item.done"
          items << event.fetch("item")
        when "response.completed"
          completed = event.fetch("response")
        when "response.failed", "response.incomplete", "error"
          raise Error, "OpenAI response failed"
        end
      end
    end
    raise Error, "OpenAI stream ended before completion" unless completed
    items = completed["output"].presence || items
    usage = completed.fetch("usage", {}) || {}
    if text.empty?
      text = items.select { |i| i["type"] == "message" }.flat_map { |i| i.fetch("content") }
        .filter_map { |part| part["text"] }.join
    end
    Response.new(text: text, output_items: items, tool_calls: items.select { |item| item["type"] == "function_call" },
      model: completed["model"] || model, usage: { input_tokens: usage["input_tokens"].to_i,
        cached_input_tokens: usage.dig("input_tokens_details", "cached_tokens").to_i, output_tokens: usage["output_tokens"].to_i })
  rescue JSON::ParserError, KeyError
    raise Error, "Invalid OpenAI stream", cause: nil
  end

  private
    def each_event(response)
      buffer = +"".b
      data = []
      response.read_body do |chunk|
        buffer << chunk.b
        while (newline = buffer.index("\n"))
          line = buffer.slice!(0, newline + 1).chomp
          if line.start_with?("data:")
            data << line.delete_prefix("data:").delete_prefix(" ")
          elsif line.empty? && data.any?
            payload = data.join("\n")
            data.clear
            yield JSON.parse(payload) unless payload == "[DONE]"
          end
        end
      end
    end
end
