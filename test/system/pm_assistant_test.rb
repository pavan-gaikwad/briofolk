require "application_system_test_case"
require_relative "../test_helpers/pm_agent_test_doubles"

# @covers PM_ASSISTANT.availability
# @covers PM_ASSISTANT.drawer
# @covers PM_ASSISTANT.policy
# @covers PM_ASSISTANT.stream
# @covers PM_ASSISTANT.voice
# @covers PM_ASSISTANT.quota
class PmAssistantDrawerTest < ApplicationSystemTestCase
  include PmAgentTestDoubles

  setup do
    @keys = %w[OPENAI_API_KEY PM_AGENT_API_KEY PM_AGENT_MONTHLY_TURN_LIMIT]
    @previous_env = ENV.to_h.slice(*@keys)
    @keys.each { |key| ENV.delete(key) }
    ENV["PM_AGENT_API_KEY"] = "test-only"
    @studio = Studio.create!(name: "Fieldwork", pm_assistant_enabled: true)
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Identity study")
    visit new_session_path
    assert_no_selector "#pm-assistant-drawer", visible: :all
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
  end

  teardown do
    @keys.each { |key| ENV.delete(key) }
    ENV.update(@previous_env)
  end

  test "only enabled configured core workspaces offer the launcher" do
    @studio.update!(pm_assistant_enabled: false)
    visit edit_studio_path(@studio)
    assert_no_selector "[data-pm-launch]", visible: :all
    check "Enable Briofolk PM Assistant"
    click_button "Save changes"
    assert_button "PM Assistant", exact: false
    ENV.delete("PM_AGENT_API_KEY")
    visit studio_path(@studio)
    assert_no_selector "#pm-assistant-drawer", visible: :all
    ENV["PM_AGENT_API_KEY"] = "test-only"
    Capybara.using_session(:pm_guest) do
      [ root_path, pricing_path, new_session_path ].each do |path|
        visit path
        assert_no_selector "[data-pm-launch], #pm-assistant-drawer", visible: :all
      end
      person = @studio.people.create!(name: "Guest", email_address: "pm-guest@example.test")
      engagement = @project.engagements.create!(person: person, role: "Reviewer", access_until: 1.day.from_now)
      visit guest_invitation_path(token: engagement.issue!)
      click_on "Enter my room"
      assert_current_path guest_room_path
      assert_no_selector "[data-pm-launch], #pm-assistant-drawer", visible: :all
    end
  end

  test "keyboard and toolbar open a focused streamed turn and refresh the underlying task list" do
    provider = ScriptedProvider.new(reply(tool("create_or_edit_tasks", project_id: @project.public_id, tasks: [ { title: "Prepare proofs" } ])),
      reply(text: "The proofs task is ready ✓."))
    with_pm_agent_doubles(provider: provider, transcriber: nil) do
      visit work_studio_project_path(@studio, @project)
      click_button "PM Assistant", exact: false
      assert_text "Focused: Identity study"
      find("#pm-prompt").send_keys(:escape)
      assert_selector "[data-pm-launch]:focus"
      find("[data-pm-launch]:focus").send_keys([ :control, "j" ])
      assert_selector "#pm-prompt:focus"
      page.execute_script(<<~JS)
        const originalFetch = window.fetch
        window.fetch = async (...args) => {
          const response = await originalFetch(...args)
          if (!response.headers.get("Content-Type")?.includes("text/event-stream")) return response
          const bytes = response.body.pipeThrough(new TransformStream({
            transform(chunk, controller) {
              for (const byte of chunk) controller.enqueue(Uint8Array.of(byte))
            }
          }))
          return new Response(bytes, { headers: response.headers })
        }
      JS
      send_prompt("Create a task for proofs")
      assert_text "The proofs task is ready ✓."
      assert_selector ".task-title[value='Prepare proofs']"
      assert_selector "#pm-assistant-drawer", visible: true
      find(".pm-transcript summary", text: /Prepare proofs/).click
      assert_link "Prepare proofs", href: studio_project_task_path(@studio, @project, @project.tasks.sole)
      assert_text "1 / 300 turns"
      find("button[aria-label='Clear focus']").click
      assert_no_text "Focused: Identity study"
      ENV["PM_AGENT_MONTHLY_TURN_LIMIT"] = "1"
      send_prompt("Another request")
      assert_text "Monthly turn limit reached"
      assert_field "Message PM Assistant", with: "Another request"
    end
  end

  test "reopening a pending deletion supports cancel and confirm with page refresh" do
    task = @project.tasks.create!(title: "Review proofs")
    search = reply(tool("search_tools", query: "delete_or_archive_work"))
    deletion = reply(tool("delete_or_archive_work", project_id: @project.public_id, kind: "task", id: task.public_id, lock_version: task.lock_version))
    with_pm_agent_doubles(provider: ScriptedProvider.new(search, deletion, search, deletion), transcriber: nil) do
      open_drawer
      send_prompt("Remove review task")
      assert_selector ".pm-card", text: "Delete Review proofs"
      click_button "New thread"
      assert_no_selector ".pm-card"
      find("select[aria-label='Recent threads']").select("Remove review task")
      assert_selector ".pm-card", text: "Review proofs"
      click_button "Cancel"
      assert_text "Cancelled."
      assert_nil task.reload.deleted_at
      send_prompt("Remove it now")
      assert_selector ".pm-card", text: "Delete Review proofs"
      click_button "Confirm"
      assert_text "Confirmed."
      assert_no_selector ".task-title[value='Review proofs']"
      assert_predicate task.reload.deleted_at, :present?
      assert_selector "#pm-assistant-drawer"
    end
  end

  test "shortcut from task details uses the task focus and restores the task dialog" do
    task = @project.tasks.create!(title: "Inspect lettering")
    visit work_studio_project_path(@studio, @project)
    find("a[aria-label='Details for Inspect lettering']").click
    within "dialog.task-panel[open]" do
      assert_field "Task name", with: task.title
      find(".panel-task-title").send_keys([ :control, "j" ])
    end
    assert_selector ".pm-focus", text: "Focused: Identity study · Inspect lettering"
    assert_selector "#pm-prompt:focus"
    find("#pm-prompt").send_keys(:escape)
    assert_selector "dialog.task-panel[open] .panel-task-title:focus"
  end

  test "review dictated draft, release mic and send voice then text" do
    provider = ScriptedProvider.new(reply(text: "Voice received."), reply(text: "Text received."))
    with_pm_agent_doubles(provider: provider, transcriber: FakeTranscriber.new("review proofs")) do
      open_drawer
      install_microphone
      fill_in "Message PM Assistant", with: "Please"
      click_button "Dictate"
      assert_text "Recording…"
      click_button "Stop recording"
      assert_field "Message PM Assistant", with: "Please review proofs"
      assert_equal 1, page.evaluate_script("window.stoppedTracks")
      click_button "Send"
      assert_text "Voice received."
      send_prompt("Thanks")
      assert_text "Text received."
      assert_equal %w[voice text], provider.requests.map { |input, _| JSON.parse(input.second.fetch("content")).fetch("modality") }
      page.execute_script("window.emptyRecording = true")
      click_button "Dictate"
      click_button "Stop recording"
      assert_text "The recording was empty"
      click_button "Dictate"
      find("button[aria-label='Close PM Assistant']").click
      assert_equal 3, page.evaluate_script("window.stoppedTracks")
      click_button "PM Assistant", exact: false
      page.execute_script("navigator.mediaDevices.getUserMedia = async () => { throw new DOMException('Denied', 'NotAllowedError') }")
      click_button "Dictate"
      assert_text "Microphone access was denied."
      page.execute_script("navigator.mediaDevices.getUserMedia = () => new Promise(resolve => window.allowMicrophone = resolve)")
      click_button "Dictate"
      find("button[aria-label='Close PM Assistant']").click
      page.execute_script("window.allowMicrophone({ getTracks: () => [{ stop: () => window.stoppedTracks++ }] })")
      assert_equal 4, page.evaluate_script("window.stoppedTracks")
    end
  end

  test "navigating between studios resets the permanent drawer" do
    other = Studio.create!(name: "Workshop", pm_assistant_enabled: true)
    other.memberships.create!(user: users(:one))
    other.pm_assistant_threads.create!(user: users(:one), title: "Workshop notes")
    with_pm_agent_doubles(provider: ScriptedProvider.new(reply(text: "Personal fieldwork reply.")), transcriber: nil) do
      open_drawer
      send_prompt("Fieldwork update")
      assert_text "Personal fieldwork reply."
      fill_in "Message PM Assistant", with: "Fieldwork draft"
      page.execute_script("Turbo.visit(arguments[0])", studio_path(other))
      assert_selector "#pm-assistant-drawer option", text: "Workshop notes", visible: :all
      assert_no_text "Personal fieldwork reply."
      assert_field "Message PM Assistant", with: ""
      assert_no_selector ".pm-focus"
      assert_text "0 / 300 turns"
    end
  end

  test "desktop and mobile layouts fit both themes" do
    with_pm_agent_doubles(provider: ScriptedProvider.new(reply(text: "The project is ready for review.")), transcriber: nil) do
      open_drawer
      send_prompt("Summarize this project")
      assert_text "The project is ready for review."
      [ [ 1440, 1000 ], [ 390, 844 ] ].each do |width, height|
        mobile = width < 768
        page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: mobile)
        if mobile
          find("button[aria-label='Close PM Assistant']").click
          find("button[aria-label='Quick actions']").click
          click_button "PM Assistant", exact: true
        end
        %w[light dark].each do |theme|
          page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
          wait_for_panel
          assert_text "1 / 300 turns"
          bounds = find(".pm-drawer-panel").rect
          assert_equal(mobile ? width : 420, bounds.width)
          assert_equal width, bounds.x + bounds.width
          assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth && document.querySelector('.pm-drawer-panel').scrollWidth <= document.querySelector('.pm-drawer-panel').clientWidth")
          save_screenshot Rails.root.join("tmp/screenshots/pm-assistant-#{width}-#{theme}.png")
        end
      end
    end
  end

  private
    def open_drawer
      visit work_studio_project_path(@studio, @project)
      click_button "PM Assistant", exact: false
      assert_selector "#pm-prompt:focus"
      wait_for_panel
    end

    def wait_for_panel
      page.driver.browser.execute_async_script(<<~JS)
        const done = arguments[0]
        Promise.all(document.querySelector(".pm-drawer-panel").getAnimations().map(animation => animation.finished)).then(() => done())
      JS
    end

    def send_prompt(text)
      fill_in "Message PM Assistant", with: text
      find("#pm-prompt").send_keys(:enter)
    end

    def reply(*calls, text: "")
      PmAgent::Providers::OpenaiResponses::Response.new(text: text, tool_calls: calls, output_items: calls, model: "test", usage: {})
    end

    def tool(name, **args)
      { "type" => "function_call", "call_id" => name, "name" => name, "arguments" => args.to_json }
    end

    def install_microphone
      page.execute_script(<<~JS)
        window.stoppedTracks = 0
        navigator.mediaDevices.getUserMedia = async () => ({ getTracks: () => [{ stop: () => window.stoppedTracks++ }] })
        window.MediaRecorder = class {
          static isTypeSupported(type) { return type === "audio/webm" }
          start() { this.state = "recording" }
          stop() {
            this.state = "inactive"
            this.ondataavailable({ data: new Blob([window.emptyRecording ? "" : "audio"]) })
            this.onstop()
          }
        }
      JS
    end
end
