require "application_system_test_case"

# @covers PROJECT_WORK.templates
# @covers PROJECT_WORK.mission
# @covers PROJECT_WORK.structure
# @covers PROJECT_WORK.history
# @covers PROJECT_WORK.home
class ProjectJourneyTest < ApplicationSystemTestCase
  test "add a project link through the files home card" do
    studio = Studio.create!(name: "Files studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Campaign assets")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    visit studio_project_artifacts_path(studio, project)
    assert_selector "h2", text: "Files and links"
    assert_selector ".inline-file-composer"
    assert_selector ".inline-file-composer", text: "Drop files here"
    fill_in "HTTPS links", with: "https://example.com/campaign-assets"
    click_button "Add to project"
    assert_link "https://example.com/campaign-assets"
    visit studio_project_path(studio, project)
    assert_selector ".overview-files", text: "1 item"
    save_screenshot Rails.root.join("tmp/screenshots/project-files-card.png")
  end

  test "complete a task directly from home" do
    studio = Studio.create!(name: "Task studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Task project")
    task = project.tasks.create!(title: "Finish the draft", target_on: studio.today, plan_actor: users(:one))
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    visit studio_project_path(studio, project)
    wait_for_turbo
    find("input[aria-label='Complete Finish the draft']:not([disabled])").click
    assert_selector "#tasks", text: "All tasks are done."
    assert_equal "done", task.reload.status
    assert_current_path studio_project_path(studio, project)
  end

  test "compact home cards open mission and project destinations" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Autumn brand campaign", mission: "Launch a distinctive campaign with a clear story and a coordinated set of assets.", done_when_text: "Creative direction agreed\nFinal assets reviewed\nHandover completed", budget_amount: 180000)
    project.phases.create!(title: "Production", status: "active")
    project.tasks.create!(title: "Develop the first creative direction", status: "in_progress")
    project.milestones.create!(title: "Creative review", target_on: studio.today - 2, plan_actor: users(:one))
    person = studio.people.create!(name: "Asha Menon", email_address: "asha@example.test")
    project.engagements.create!(person: person, role: "Creative collaborator", access_until: 1.month.from_now)
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    visit studio_project_path(studio, project)
    assert_selector ".project-overview > [data-layout-card]", count: 5
    assert_no_selector "#mission-details", visible: true
    save_screenshot Rails.root.join("tmp/screenshots/project-home-cards-desktop.png")
    find("button[aria-label='Open mission']").click
    assert_selector "#mission-details:popover-open", text: "Handover completed"
    find("button[aria-label='Complete Creative direction agreed']").click
    wait_for_turbo
    assert_selector ".mission-subtitle", text: "1/3 criteria"
    find(".project-tabs-more summary").click
    assert_selector ".project-tabs-more[open]"
    within(".project-tabs-more") { click_link "People" }
    assert_selector "h2", text: "People in this project"
    visit studio_project_path(studio, project)
    click_link "Open conversations →"
    find("summary", text: "Private conversations", exact_text: true).click
    assert_text "Creative collaborator"
    visit studio_project_path(studio, project)
    within(".project-tabs") { find(".project-tabs-more summary").click; click_on "Money", exact: true }
    assert_selector "h2", text: "Overall budget"
    visit studio_project_path(studio, project)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    %w[light dark].each do |theme|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
      assert_no_overflow
      save_screenshot Rails.root.join("tmp/screenshots/project-home-cards-#{theme}-mobile.png")
      find("button[aria-label='Open mission']").click
      assert_selector "#mission-details:popover-open", text: "Handover completed"
      assert_no_overflow
      find("button[aria-label='Close mission']").click
    end
  end

  test "create song shape work and review dates on desktop and mobile" do
    Template.install_starters!
    studio = Studio.create!(name: "Open Window")
    studio.memberships.create!(user: users(:one))
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    within("main") { click_on "New project" }
    click_on "Use Song"
    wait_for_turbo
    find("summary", text: "Structure").click
    assert_text "Final master"
    fill_in "Project name", with: "River"
    fill_in "Mission", with: "Make a warm, intimate record about finding our way home."
    wait_for_turbo
    find("summary", text: "Goals & dates").click
    fill_in "Done when", with: "Master approved\nArtwork delivered"
    fill_in "Phases", with: "Writing\nRecording\nMix\nMaster"
    assert_field "Project name", with: "River"
    assert_field "Phases", with: "Writing\nRecording\nMix\nMaster"
    click_on "Create project"
    assert_selector "h1", text: "River"
    wait_for_turbo
    find("button[aria-label='Open mission']").click
    find("button[aria-label='Complete Master approved']").click
    wait_for_turbo
    find("button[aria-label='Open mission']").click
    assert_selector "button[aria-pressed=true]", text: "Master approved"
    find("button[aria-label='Close mission']").click
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_on "Edit project"
    fill_in "Done when", with: "Master approved\nArtwork ready"
    click_on "Save project"
    wait_for_turbo
    find("button[aria-label='Open mission']").click
    assert_selector "button[aria-pressed=true]", text: "Master approved"
    find("button[aria-label='Close mission']").click
    within(".project-tabs") { click_on "Tasks", exact: true }
    find("a[aria-label='Edit phase Recording']").click
    select "Active", from: "State"
    fill_in "Start date", with: Date.new(2026, 9, 10)
    fill_in "Target date", with: Date.new(2026, 9, 12)
    click_on "Save phase"
    assert_text "Work saved."
    find(".work-secondary summary", text: "Structure & milestones", exact_text: true).click
    click_on "Add milestone"
    fill_in "Name", with: "First listen"
    select "Recording", from: "Phase"
    fill_in "Target date", with: Date.new(2026, 9, 11)
    click_on "Save milestone"
    find(".editor-milestone", text: "First listen").click
    fill_in "Target date", with: Date.new(2026, 9, 13)
    click_on "Save milestone"
    find(".work-secondary > summary", text: "Structure & milestones", exact_text: true).click
    assert_selector ".history-list", text: "September 11, 2026 → September 13, 2026"
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/project-work-desktop.png")
    within(".project-tabs") { click_on "Home", exact: true }
    assert_selector "#overdue", text: "Recording"
    assert_selector ".project-overview > [data-layout-card]", count: 5
    assert_selector ".overview-files"
    assert_selector ".overview-conversations"
    wait_for_turbo
    find("button[aria-label='Open mission']").click
    assert_text "Last updated"
    find("button[aria-label='Close mission']").click
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/project-home-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/project-home-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/project-home-dark-mobile.png")
    within(".project-tabs") { click_on "Tasks", exact: true }
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/project-work-dark-mobile.png")
  end

  test "start a blank project with only a name on a compact form" do
    Template.install_starters!
    studio = Studio.create!(name: "New beginnings")
    studio.memberships.create!(user: users(:one))
    visit new_session_path
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.current_window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "light" } ])
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_text "New beginnings"
    visit new_studio_project_path(studio, template_id: Template.find_by!(key: "blank", studio_id: nil).id)
    assert_selector ".creation-option:not([open])", count: 3
    assert_no_selector "textarea#phase_names", visible: true
    assert_no_field "Count 1"
    click_on "About sub-projects"
    assert_text "When to use sub-projects"
    click_on "Close", exact: true
    choose "Yes, add sub-projects"
    assert_field "Count 1", with: "1"
    save_screenshot Rails.root.join("tmp/screenshots/subprojects-expanded.png")
    assert_no_field "Count 2"
    click_on "Add another group"
    assert_field "Count 2", with: "1"
    choose "No", exact: true
    assert_no_field "Count 1"
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/project-creation-desktop.png")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert_no_overflow
    save_screenshot Rails.root.join("tmp/screenshots/project-creation-mobile.png")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ])
    save_screenshot Rails.root.join("tmp/screenshots/project-creation-dark-mobile.png")
    fill_in "Project name", with: "First light"
    assert_field "Project name", with: "First light"
    click_on "Create project"
    assert_selector "h1", text: "First light"
    project = studio.projects.find_by!(title: "First light")
    assert_equal "active", project.status
    assert_empty project.phases
    assert_empty project.children
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
end
