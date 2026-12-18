require "application_system_test_case"

# @covers COLLABORATIVE_MENTIONS.compose
# @covers COLLABORATIVE_MENTIONS.identity
# @covers COLLABORATIVE_MENTIONS.audience
# @covers COLLABORATIVE_MENTIONS.inbox
class CollaborativeMentionsTest < ApplicationSystemTestCase
  test "comments_surface keyboard pointer mobile themes and validation recovery" do
    studio = Studio.create!(name: "Mentions studio")
    studio.memberships.create!(user: users(:one))
    studio.memberships.create!(user: users(:two), display_name: users(:one).name)
    person = studio.people.find_by!(user: users(:two))
    person.update!(email_address: "visible@example.test")
    project = studio.projects.create!(title: "Film")
    task = project.tasks.create!(title: "Cut")
    file = project.artifacts.create!(url: "https://example.com/draft")
    decision = project.decisions.create!(statement: "Ship it", user: users(:one))
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    paths = [ studio_project_comments_path(studio, project, task_id: task),
      studio_project_comments_path(studio, project, artifact_id: file),
      studio_project_decision_path(studio, project, decision), studio_project_task_path(studio, project, task) ]
    paths.each_with_index do |path, index|
      if index.odd?
        page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
        page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
      else
        page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
        page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
      end
      if index == 3
        visit work_studio_project_path(studio, project)
        find("a[aria-label='Details for Cut']").click
        assert_selector "#task_details .comment-composer"
      else
        visit path
      end
      type_comment "email@example.test"
      assert_no_selector ".mention-picker:not([hidden])"
      type_comment "Note @"
      assert_selector ".mention-picker:not([hidden])"
      assert_selector ".mention-picker button[data-person-id='#{person.id}']", text: "visible@example.test"
      assert_no_selector ".mention-picker button[data-person-id='all']"
      press_key "Escape", 27
      assert_no_selector ".mention-picker:not([hidden])"
      type_comment "Note @visible"
      assert_selector ".mention-picker button:not([hidden])", count: 1
      if index.even?
        press_key "ArrowDown", 40
        assert_selector ".mention-picker button:focus"
        press_key "Enter", 13
      else
        find(".mention-picker button[data-person-id='#{person.id}']").click
      end
      assert_equal "Note @#{person.studio_name} ", find_field("Your comment").value
      assert_equal 0, project.comments.count - index
      assert_equal person.id, JSON.parse(find(".comment-composer input[data-mentions-target='selected']", visible: false).value).sole["person_id"]
      if index.zero?
        page.execute_script("const input = document.querySelector('#comment_body'); const ref = JSON.parse(document.querySelector('[data-mentions-target=selected]').value)[0]; input.setSelectionRange(ref.end, ref.end)")
        page.driver.browser.execute_cdp("Input.insertText", text: "x")
        assert_equal [], JSON.parse(find(".comment-composer input[data-mentions-target='selected']", visible: false).value)
        press_key "Backspace", 8
        assert_equal [], JSON.parse(find(".comment-composer input[data-mentions-target='selected']", visible: false).value)
        type_comment "Note @visible"
      assert_selector ".mention-picker button:not([hidden])", count: 1
        press_key "Enter", 13
        page.execute_script("const input = document.querySelector('#comment_body'); input.removeAttribute('maxlength'); input.value += 'x'.repeat(4000); input.dispatchEvent(new Event('input', {bubbles:true}))")
        click_button "Post comment"
        assert_selector "[role=alert]"
        assert_equal person.id, JSON.parse(find(".comment-composer input[data-mentions-target='selected']", visible: false).value).sole["person_id"]
        page.execute_script("const input = document.querySelector('#comment_body'); input.value = input.value.slice(0, -4000); input.dispatchEvent(new Event('input', {bubbles:true}))")
      end
      assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
      click_button "Post comment"
      assert_selector ".comment-body mark[data-person-id='#{person.id}']", text: "@#{person.studio_name}"
    end
    assert_equal 4, Notification.mentions.where(user: users(:two)).count
  end

  # @covers COLLABORATIVE_MENTIONS.assignment
  test "tasks_surface quick add full form rows page and panel preserve mentions and assignment" do
    studio = Studio.create!(name: "Task mentions")
    studio.memberships.create!(user: users(:one))
    studio.memberships.create!(user: users(:two))
    person = studio.people.find_by!(user: users(:two))
    project = studio.projects.create!(title: "Film")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"

    visit studio_project_new_work_item_path(studio, project, kind: "tasks")
    select users(:one).name, from: "Assigned to"
    choose_task_mention "Name", person
    assert_selector ".mention-inline-pill", visible: false, text: person.studio_name
    assert_selector 'select[name="work_item[assignee_id]"]:disabled'
    replace_task_text "Name", "Plain"
    assert_selector 'select[name="work_item[assignee_id]"]:not(:disabled)'
    assert_equal studio.people.find_by!(user: users(:one)).id.to_s, find_field("Assigned to").value
    select "Unassigned", from: "Assigned to"
    replace_task_text "Name", "Still plain"
    assert_equal "", find_field("Assigned to").value
    choose_task_mention "Name", person
    choose_task_mention "Description", person
    click_button "Save task"
    assert_selector ".editor-task"
    task = project.tasks.order(:id).last
    assert_equal person.id, task.assignee_id
    assert_equal 2, task.mention_occurrences.count

    within("#task-row-#{task.id}") do
      choose_task_mention "Task name", person
      find_field("Task name").send_keys(:enter)
    end
    assert_text "Saved"
    assert_equal 2, task.reload.mention_occurrences.count

    visit studio_project_task_path(studio, project, task)
    choose_task_mention "Description", person
    click_button "Save details"
    assert_text "Task saved."
    assert_equal 2, task.reload.mention_occurrences.count

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    visit work_studio_project_path(studio, project)
    choose_task_mention "Add task", person
    input = find_field("Add task")
    page.execute_script("arguments[0].setSelectionRange(arguments[0].value.length, arguments[0].value.length)", input)
    page.driver.browser.execute_cdp("Input.insertText", text: "@")
    me = studio.people.find_by!(user: users(:one))
    within(".editor-add-task") { find("button[data-person-id='#{me.id}']").click }
    assert_selector ".mention-inline-pill", visible: false, text: person.studio_name
    page.execute_script("arguments[0].setSelectionRange(0, arguments[1])", input, "@#{person.studio_name} ".length)
    page.driver.browser.execute_cdp("Input.insertText", text: "")
    assert_selector ".mention-inline-pill", visible: false, text: me.studio_name
    replace_task_text "Add task", "No title mention"
    find_field("Add task").send_keys(:enter)
    assert_text "Saved"
    assert_nil project.tasks.order(:id).last.assignee_id
    choose_task_mention "Add task", person
    assert_selector ".mention-inline-pill", visible: false, text: person.studio_name
    find_field("Add task").send_keys(:enter)
    assert_text "Saved"
    quick = project.tasks.order(:id).last
    assert_equal person.id, quick.assignee_id
    find("#task-row-#{quick.id} a.task-details-link").click
    within("#task_details") do
      replace_task_text "Task name", "Review @#{person.studio_name}"
      press_key "Enter", 13
      assert_equal "Review @#{person.studio_name} ", find_field("Task name").value
      assert_equal "@#{person.studio_name}", quick.reload.title
      choose_task_mention "Description", person
      select "Unassigned", from: "Assignee"
    end
    assert_text "Task saved."
    assert_nil quick.reload.assignee_id
    assert_equal 2, quick.mention_occurrences.count
  end

  test "content_surface accessible_ui directory project and work controls support keyboard mentions" do
    studio = Studio.create!(name: "Content mentions")
    studio.memberships.create!(user: users(:one))
    studio.memberships.create!(user: users(:two))
    person = studio.people.find_by!(user: users(:two))
    project = studio.projects.create!(title: "Film")
    client = studio.clients.create!(name: "Client")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    [ [ edit_studio_client_path(studio, client), "Client notes", "Save client", client, "notes" ],
      [ edit_studio_person_path(studio, person), "Notes", "Save person", person, "notes" ],
      [ edit_studio_project_path(studio, project), "Mission", "Save project", project, "mission" ],
      [ studio_project_new_work_item_path(studio, project, kind: "phases"), "Name", "Save phase", nil, "title" ],
      [ new_studio_project_decision_path(studio, project), "Decision", "Add decision", nil, "statement" ] ].each_with_index do |(path, label, button, record, field), index|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: index.odd? ? 390 : 1440, height: 1000, deviceScaleFactor: 1, mobile: index.odd?)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: index.odd? ? "dark" : "light" } ])
      visit path
      replace_task_text label, "@"
      assert_selector ".mention-picker:not([hidden])"
      page.execute_script("arguments[0].dispatchEvent(new KeyboardEvent('keydown', {key: 'ArrowDown', bubbles: true, cancelable: true}))", find_field(label))
      assert_selector ".mention-picker button:focus"
      choose_task_mention label, person
      assert_equal "@#{person.studio_name} ", find_field(label).value
      assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")
      click_button button
      record ||= field == "title" ? project.phases.order(:id).last : project.decisions.order(:id).last
      assert_equal person.id, record.reload.mention_occurrences.where(field: field).sole.person_id
    end
  end

  test "content_surface project creation binds phase lines and numbered child selections" do
    studio = Studio.create!(name: "Expanded mentions")
    studio.memberships.create!(user: users(:one))
    studio.memberships.create!(user: users(:two))
    person = studio.people.find_by!(user: users(:two))
    shape = { phases: [], milestones: [], deliverables: [] }
    template = Template.create!(studio: studio, key: SecureRandom.uuid, name: "Parent", category: "Test", structure: shape)
    child_template = Template.create!(studio: studio, key: SecureRandom.uuid, name: "Child", category: "Test", structure: shape)
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit new_studio_project_path(studio, template_id: template.id)
    page.execute_script("document.querySelectorAll('details').forEach(details => details.open = true)")
    fill_in "Project name", with: "Expanded"
    choose_task_mention "Mission", person
    choose_task_mention "Done when", person
    choose_task_mention "Phases", person
    choose "Yes, add sub-projects"
    select "Child", from: "Template 1"
    choose_task_mention "Name 1", person
    select "2", from: "Count 1"
    click_button "Create project"
    assert_text "Project created."
    project = studio.projects.find_by!(title: "Expanded")
    assert_equal 2, project.mention_occurrences.count
    assert_equal person.id, project.phases.sole.mention_occurrences.sole.person_id
    assert_equal 2, project.children.count
    project.children.each { |child| assert_equal person.id, child.mention_occurrences.sole.person_id }
    assert_equal 4, Notification.mentions.where(studio: studio, user: users(:two)).count
    find('button[popovertarget="mission-details"]').click
    assert_selector 'mark[data-person-id="' + person.id.to_s + '"]', minimum: 2
  end

  private
    def replace_task_text(label, text)
      input = find_field(label)
      input.click
      page.execute_script("arguments[0].select()", input)
      page.driver.browser.execute_cdp("Input.insertText", text: text)
      wait_for_turbo
    end

    def choose_task_mention(label, person)
      replace_task_text(label, "@")
      input = find_field(label)
      within(input.find(:xpath, "ancestor::div[contains(@class, 'mention-field')]")) do
        find("button[data-person-id='#{person.id}']").click
      end
    end

    # Use Chrome's trusted input events; macOS WebDriver occasionally drops send_keys.
    def type_comment(text)
      find_field("Your comment").click
      page.execute_script("document.querySelector('#comment_body').select()")
      page.driver.browser.execute_cdp("Input.insertText", text: text)
      wait_for_turbo
    end

    def press_key(key, code)
      wait_for_turbo
      page.driver.browser.execute_cdp("Input.dispatchKeyEvent", type: "keyDown", key: key, code: key, windowsVirtualKeyCode: code, text: key == "Enter" ? "\r" : "")
      page.driver.browser.execute_cdp("Input.dispatchKeyEvent", type: "keyUp", key: key, windowsVirtualKeyCode: code)
      wait_for_turbo
    end
end
