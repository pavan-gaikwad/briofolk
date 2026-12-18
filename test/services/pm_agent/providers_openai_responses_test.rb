# @covers PM_ASSISTANT.stream
require "test_helper"

class PmAgentProvidersOpenaiResponsesTest < ActiveSupport::TestCase
  Provider = PmAgent::Providers::OpenaiResponses

  def provider(events, code: "200", &inspect_request)
    stream = events.map { |event| "event: #{event[:type]}\r\ndata: #{event.to_json}\r\n\r\n" }.join
    requester = lambda do |uri, request, &receive|
      inspect_request&.call(uri, request)
      response = Struct.new(:code).new(code)
      response.define_singleton_method(:read_body) { |&sink| stream.b.bytes.each_slice(7) { |bytes| sink.call(bytes.pack("C*")) } }
      receive.call(response)
    end
    Provider.new(http_requester: requester)
  end

  test "streams fragmented UTF8 and normalizes completed items, calls, model and usage" do
    item = { type: "function_call", call_id: "call1", name: "search_tools", arguments: "{}" }
    events = [ { type: "response.output_text.delta", delta: "café" }, { type: "response.output_item.done", item: item },
      { type: "response.completed", response: { model: "resolved", output: [ item ], usage: {
        input_tokens: 7, input_tokens_details: { cached_tokens: 3 }, output_tokens: 2 } } } ]
    original = ENV["PM_AGENT_MODEL"]
    %w[gpt-5-mini O3 gpt-4.1-mini].each do |model|
      ENV["PM_AGENT_MODEL"] = model
      deltas = []
      adapter = provider(events) do |uri, request|
        assert_equal "#{PmAgent.base_url}/responses", uri.to_s
        assert_equal "POST", request.method
        payload = JSON.parse(request.body)
        assert_equal model, payload["model"]
        assert_equal true, payload["stream"]
        assert_equal "briofolk-pm-agent-v1", payload["prompt_cache_key"]
        assert_equal [ "sample" ], payload["input"]
        assert_equal [ { "name" => "search_tools" } ], payload["tools"]
        assert_equal(model != "gpt-4.1-mini", payload.dig("reasoning", "effort") == "low")
      end
      response = adapter.call(input: [ "sample" ], tools: [ { name: "search_tools" } ], on_delta: deltas.method(:<<))
      assert_equal [ "café" ], deltas
      assert_equal "café", response.text
      assert_equal [ item.stringify_keys ], response.tool_calls
      assert_equal response.tool_calls, response.output_items
      assert_equal({ input_tokens: 7, cached_input_tokens: 3, output_tokens: 2 }, response.usage)
      assert_equal "resolved", response.model
    end
  ensure
    ENV["PM_AGENT_MODEL"] = original
  end

  test "provider and HTTP failures and unfinished streams report safe errors" do
    secret = "sk-secret-never-echo"
    original = ENV["OPENAI_API_KEY"]
    ENV["OPENAI_API_KEY"] = secret
    [ provider([ { type: "error", message: secret } ]), provider([ { type: "response.failed", response: { error: secret } } ]),
      provider([]), provider([], code: "401") ].each do |adapter|
      error = assert_raises(PmAgent::Http::Error) { adapter.call(input: [], tools: []) }
      refute_includes error.full_message, secret
    end
  ensure
    ENV["OPENAI_API_KEY"] = original
  end
end
