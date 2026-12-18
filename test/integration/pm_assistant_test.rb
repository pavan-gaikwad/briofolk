# @covers PM_ASSISTANT.availability
# @covers PM_ASSISTANT.scope
# @covers PM_ASSISTANT.policy
# @covers PM_ASSISTANT.stream
# @covers PM_ASSISTANT.quota
# @covers PM_ASSISTANT.voice
require "test_helper"
require_relative "../test_helpers/pm_agent_test_doubles"

class PmAssistantTest < ActionDispatch::IntegrationTest
  include PmAgentTestDoubles

  setup do
    @keys = %w[OPENAI_API_KEY PM_AGENT_API_KEY PM_AGENT_MONTHLY_TURN_LIMIT]
    @saved_env = ENV.to_h.slice(*@keys)
    @keys.each { |key| ENV.delete(key) }
    ENV["PM_AGENT_API_KEY"] = "test"
    @owner, @member = users(:one), users(:two)
    @studio = Studio.create!(name: "PM Studio", pm_assistant_enabled: true)
    @studio.memberships.create!(user: @owner)
    @project = @studio.projects.create!(title: "Launch")
    @thread = @studio.pm_assistant_threads.create!(user: @owner)
    sign_in_as(@owner)
  end

  teardown do
    @keys.each { |key| ENV.delete(key) }
    ENV.update(@saved_env)
  end

  test "owner controls availability in Studio Admin" do
    @studio.update!(pm_assistant_enabled: false)
    ENV.delete("PM_AGENT_API_KEY")
    get edit_studio_path(@studio)
    assert_select "input[type=checkbox][name='studio[pm_assistant_enabled]']"
    assert_match(/core team members share 300 turns per month/i, response.body)
    assert_match(/server API key/, response.body)
    patch studio_path(@studio), params: { studio: { pm_assistant_enabled: "1" } }
    assert_redirected_to studio_path(@studio)
    assert_predicate @studio.reload, :pm_assistant_enabled?
    sign_in_member
    get edit_studio_path(@studio)
    assert_select "input[name='studio[pm_assistant_enabled]']", count: 0
    patch studio_path(@studio), params: { studio: { pm_assistant_enabled: "0" } }
    assert_response :forbidden
    assert_predicate @studio.reload, :pm_assistant_enabled?
  end

  test "every endpoint requires both gates and a current studio member" do
    @studio.update!(pm_assistant_enabled: false)
    assert_all_unavailable
    @studio.update!(pm_assistant_enabled: true)
    ENV.delete("PM_AGENT_API_KEY")
    assert_all_unavailable
    ENV["PM_AGENT_API_KEY"] = "configured"
    sign_in_as(@member)
    assert_all_unavailable
    reset!
    Current.reset
    assert_all_unavailable
    person = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = @project.engagements.create!(person: person, role: "Reviewer", access_until: 1.day.from_now)
    engagement.accept!(engagement.issue!)
    jar = ActionDispatch::TestRequest.create.cookie_jar
    jar.signed[:guest_session_id] = engagement.guest_sessions.last.id
    cookies["guest_session_id"] = jar[:guest_session_id]
    assert_all_unavailable
  end

  test "thread references always belong to the current member" do
    sign_in_member
    get studio_assistant_threads_path(@studio)
    assert_empty response.parsed_body.fetch("threads")
    thread_endpoints.each do |verb, path|
      public_send(verb, path, as: :json)
      assert_response :not_found
    end
    run_turn(thread_id: @thread.public_id)
    assert_response :not_found
    assert PmAssistantThread.exists?(@thread.id)
  end

  test "recent personal threads, visible project anchors and safe card fields" do
    private_project = @studio.projects.create!(title: "Hidden", visibility: "private")
    post studio_assistant_threads_path(@studio), params: { project_id: private_project.public_id }, as: :json
    assert_response :not_found
    post studio_assistant_threads_path(@studio), params: { project_id: @project.public_id }, as: :json
    assert_response :created
    assert_equal @project.public_id, response.parsed_body.fetch("project_id")
    created = @studio.pm_assistant_threads.find_by!(public_id: response.parsed_body.fetch("public_id"))
    created.issue_confirmation!(tool_name: "test", arguments: { private: true }, details: { label: "Item" }, summary: "Proceed?")
    get studio_assistant_thread_path(@studio, created)
    assert_equal %w[details expires_at summary token tool_name], response.parsed_body.fetch("pending_confirmation").keys.sort
    assert_equal created.public_id, response.parsed_body.fetch("public_id")
    assert_empty response.parsed_body.fetch("display_messages")
    refute response.parsed_body.key?("protocol_messages")
    assert_equal({ "used" => 0, "limit" => 300 }, response.parsed_body.fetch("usage"))
    travel 11.minutes do
      get studio_assistant_thread_path(@studio, created)
      assert_nil response.parsed_body.fetch("pending_confirmation")
    end
    10.times { |i| @studio.pm_assistant_threads.create!(user: @owner, title: i.to_s, last_active_at: (i + 1).minutes.from_now) }
    get studio_assistant_threads_path(@studio)
    assert_equal 9.downto(0).map(&:to_s), response.parsed_body.fetch("threads").pluck("title")
    assert_equal 0, response.parsed_body.dig("usage", "used")
    delete studio_assistant_thread_path(@studio, created)
    assert_response :no_content
    refute PmAssistantThread.exists?(created.id)
  end

  test "focused SSE turn streams committed task activity in order and persists the reply" do
    provider = ScriptedProvider.new(reply(create_task), reply(text: "Created"))
    with_pm_agent_doubles(provider: provider, transcriber: nil) do
      run_turn(focus: { project_id: @project.public_id, user_id: @member.id }, modality: "voice")
    end
    assert_response :success
    assert_equal "text/event-stream", response.media_type
    assert_equal "no-cache", response.headers["Cache-Control"]
    assert_equal "no", response.headers["X-Accel-Buffering"]
    assert_equal %w[thread status tool_start tool_result mutations_applied text_delta done], events.map(&:first)
    assert_equal "voice", JSON.parse(provider.requests.first.first.second.fetch("content")).fetch("modality")
    assert_equal "Write brief", @project.tasks.sole.title
    assert_equal 1, events.last.last.dig("usage", "used")
    saved = @studio.pm_assistant_threads.find_by!(public_id: events.first.last.fetch("public_id"))
    assert_equal "Created", saved.display_messages.last.fetch("text")
  end

  test "signed HTTP cards can execute once, expire or be cancelled" do
    @studio.update!(client_item_visibility_enabled: true)
    token = request_card
    [ nil, 42, { invalid: true }, "bad signature" ].each do |invalid|
      confirm(invalid)
      assert_response :not_found
    end
    confirm(token)
    assert_response :success
    assert response.parsed_body.dig("result", "mutated")
    assert_nil response.parsed_body.dig("thread", "pending_confirmation")
    assert_predicate @project.tasks.sole, :visible_to_clients?
    confirm(token)
    assert_response :not_found
    token = request_card
    travel 11.minutes do
      confirm(token)
      assert_response :not_found
    end
    token = request_card
    replacement = request_card
    post studio_assistant_thread_cancel_path(@studio, @thread), params: { token: token }, as: :json
    assert_response :not_found
    token = replacement
    post studio_assistant_thread_cancel_path(@studio, @thread), params: { token: token }, as: :json
    assert_response :success
    assert_nil response.parsed_body.fetch("thread").fetch("pending_confirmation")
    confirm(token)
    assert_response :not_found
    assert_equal 1, @project.tasks.count
  end

  test "a stale confirmation returns a retryable error" do
    task = @project.tasks.create!(title: "Keep")
    args = { project_id: @project.public_id, kind: "task", id: task.public_id, lock_version: task.lock_version }
    raw = @thread.issue_confirmation!(tool_name: "delete_or_archive_work", arguments: args, summary: "Delete?")
    task.update!(title: "Changed")
    confirm(PmAgent::Runner.verifier.generate(raw, purpose: @thread.public_id))
    assert_response :unprocessable_entity
    assert_nil task.reload.deleted_at
  end

  test "prompt and monthly checks return JSON before streaming and deletion preserves quota" do
    ENV["PM_AGENT_MONTHLY_TURN_LIMIT"] = "1"
    provider = ScriptedProvider.new(reply(text: "Okay"))
    with_pm_agent_doubles(provider: provider, transcriber: nil) do
      [ nil, " ", "x" * 4_001 ].each do |prompt|
        run_turn(prompt: prompt)
        assert_response :unprocessable_entity
        assert_equal "application/json", response.media_type
      end
      run_turn(thread_id: @thread.public_id, prompt: "x" * 4_000)
      assert_response :success
      delete studio_assistant_thread_path(@studio, @thread)
      assert_response :no_content
      run_turn
      assert_response :too_many_requests
      assert_equal({ "error" => "Monthly turn limit reached", "usage" => { "used" => 1, "limit" => 1 } }, response.parsed_body)
      post studio_assistant_transcribe_path(@studio)
      assert_response :too_many_requests
      assert_equal 1, provider.requests.length
      assert_empty @studio.pm_assistant_threads.reload
    end
  end

  test "quota race emits one terminal error without calling the provider" do
    ENV["PM_AGENT_MONTHLY_TURN_LIMIT"] = "1"
    provider = ScriptedProvider.new
    with_pm_agent_doubles(provider: provider, transcriber: nil) do
      PmAgent.provider_factory = lambda do
        @thread.pm_assistant_runs.create!(studio: @studio, user: @owner, status: "completed")
        provider
      end
      run_turn(thread_id: @thread.public_id)
    end
    assert_response :success
    assert_equal %w[thread error], events.map(&:first)
    assert_equal 1, events.last.last.dig("usage", "used")
    assert_empty provider.requests
  end

  test "provider failure delivers a safe error after persisting partial activity" do
    provider = ScriptedProvider.new(reply(create_task), ->(_) { raise PmAgent::Http::Error, "upstream details" })
    with_pm_agent_doubles(provider: provider, transcriber: nil) do
      run_turn(thread_id: @thread.public_id, focus: { project_id: @project.public_id })
    end
    assert_equal "error", events.last.first
    assert_equal 0, events.last.last.dig("usage", "used")
    refute_includes response.body, "upstream details"
    assert @thread.reload.display_messages.last.fetch("interrupted")
    assert_equal "Write brief", @project.tasks.sole.title
  end

  test "a running thread cannot be deleted" do
    @thread.pm_assistant_runs.create!(studio: @studio, user: @owner)
    delete studio_assistant_thread_path(@studio, @thread)
    assert_response :conflict
    assert PmAssistantThread.exists?(@thread.id)
  end

  test "multipart dictation validates size and type and maps provider failures" do
    transcript = Struct.new(:code, :body).new("200", { text: "Write brief" }.to_json)
    calls = 0
    transport = ->(_uri, _request, &block) { calls += 1; block.call(transcript) }
    with_pm_agent_doubles(provider: nil, transcriber: PmAgent::Transcriber.new(http_requester: transport)) do
      transcribe("audio")
      assert_response :success
      assert_equal({ "text" => "Write brief", "modality" => "voice" }, response.parsed_body)
      [ [ "", "audio/webm" ], [ "x", "text/plain" ], [ "x" * (10.megabytes + 1), "audio/webm" ] ].each do |bytes, mime|
        transcribe(bytes, mime)
        assert_response :unprocessable_entity
      end
      assert_equal 1, calls
      transcript.body = { text: " " }.to_json
      transcribe("audio")
      assert_response :unprocessable_entity
      transcript.code = "503"
      transcribe("audio")
      assert_response :bad_gateway
      assert_equal "Voice transcription failed", response.parsed_body.fetch("error")
    end
  end

  test "burst limits are independent per user and expire" do
    with_pm_agent_doubles(provider: nil, transcriber: FakeTranscriber.new("Hello")) do
      10.times do
        run_turn(prompt: "")
        assert_response :unprocessable_entity
      end
      run_turn
      assert_response :too_many_requests
      assert_equal "Rate limit exceeded. Try again in a minute.", response.parsed_body.fetch("error")
      15.times do
        post studio_assistant_transcribe_path(@studio)
        assert_response :success
      end
      post studio_assistant_transcribe_path(@studio)
      assert_response :too_many_requests
      assert_equal "Too many voice requests. Try again in a minute.", response.parsed_body.fetch("error")
      sign_in_member
      run_turn(prompt: "")
      assert_response :unprocessable_entity
      sign_in_as(@owner)
      travel 61.seconds do
        run_turn(prompt: "")
        assert_response :unprocessable_entity
        post studio_assistant_transcribe_path(@studio)
        assert_response :success
      end
    end
  end

  private
    def sign_in_member
      @studio.memberships.create!(user: @member)
      sign_in_as(@member)
    end

    def thread_endpoints
      [ [ :get, studio_assistant_thread_path(@studio, @thread) ], [ :delete, studio_assistant_thread_path(@studio, @thread) ],
        [ :post, studio_assistant_thread_confirm_path(@studio, @thread) ], [ :post, studio_assistant_thread_cancel_path(@studio, @thread) ] ]
    end

    def assert_all_unavailable
      endpoints = thread_endpoints + [ [ :get, studio_assistant_threads_path(@studio) ], [ :post, studio_assistant_threads_path(@studio) ],
        [ :post, studio_assistant_runs_path(@studio) ], [ :post, studio_assistant_transcribe_path(@studio) ] ]
      endpoints.each do |verb, path|
        public_send(verb, path, headers: { "Accept" => path.end_with?("/runs") ? "text/event-stream" : "application/json" })
        assert_response :not_found
      end
    end

    def run_turn(**params)
      post studio_assistant_runs_path(@studio), params: { prompt: "Make task" }.merge(params), as: :json,
        headers: { "Accept" => "text/event-stream" }
    end

    def events
      response.body.split("\n\n").map do |frame|
        name, data = frame.lines
        [ name.chomp.delete_prefix("event: "), JSON.parse(data.delete_prefix("data: ")) ]
      end
    end

    def reply(*calls, text: "")
      PmAgent::Providers::OpenaiResponses::Response.new(text: text, tool_calls: calls, output_items: calls, model: "test", usage: {})
    end

    def create_task(**attributes)
      args = { project_id: @project.public_id, tasks: [ { title: "Write brief", **attributes } ] }
      { "type" => "function_call", "call_id" => "create", "name" => "create_or_edit_tasks", "arguments" => args.to_json }
    end

    def request_card
      with_pm_agent_doubles(provider: ScriptedProvider.new(reply(create_task(visible_to_clients: true))), transcriber: nil) do
        run_turn(thread_id: @thread.public_id, focus: { project_id: @project.public_id })
        assert_response :success
        events.to_h.fetch("confirmation_required").fetch("token")
      end
    end

    def confirm(token)
      post studio_assistant_thread_confirm_path(@studio, @thread), params: { token: token }, as: :json
    end

    def transcribe(bytes, mime = "audio/webm")
      file = Rack::Test::UploadedFile.new(StringIO.new(bytes), mime, original_filename: "recording.webm")
      post studio_assistant_transcribe_path(@studio), params: { audio: file }
    end
end
