require "application_system_test_case"

# @covers PROJECT_WORK.layout
# @covers REUSABLE_WORK.layout
class ProjectCustomizationTest < ApplicationSystemTestCase
  setup do
    @studio = Studio.create!(name: "Custom studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "Custom release", mission: "A private mission", budget_amount: 2300)
    @project.tasks.create!(title: "Keep this task")
    @project.decisions.create!(statement: "Use the live take", user: users(:one))
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    visit studio_project_path(@studio, @project)
  end

  test "customize tabs cards widths and reset at phone and desktop sizes" do
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Customize layout"
    within "#project-customize" do
      assert_selector "input[aria-label='Show tab Home'][disabled][checked]"
      find("input[aria-label='Show tab Tasks']").set(false)
      find("button[aria-label='Move tabs Files up']").click
      find("input[aria-label='Show card Money']").set(true)
      find("input[aria-label='Show card Decisions']").set(true)
      find("input[aria-label='Show card Overdue']").set(false)
      find("input[aria-label='Show card Conversations']").set(false)
      find("select[aria-label='Tasks width']").find("option", text: "Full width").select_option
      find("button[aria-label='Move cards Money up']").click
      click_button "Save layout"
    end
    assert_selector ".overview-money", text: "Committed costs"
    assert_selector ".overview-decisions", text: "Use the live take"
    assert_no_selector "#overdue, .overview-conversations"
    assert_selector "#tasks[data-layout-span='full']"
    assert page.evaluate_script("Math.abs(document.querySelector('#tasks').getBoundingClientRect().width - document.querySelector('.project-overview').getBoundingClientRect().width) < 2"), "Full-width Tasks must fill the grid"
    find(".project-tabs-more summary").click
    within ".project-tabs-more" do
      click_link "Tasks"
    end
    assert_selector ".project-tabs-more[open] a[aria-current='page']", text: "Tasks"
    within(".project-tabs") { click_link "Home", exact: true }
    [ 390, 1440 ].each do |width|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 1000, deviceScaleFactor: 1, mobile: width == 390)
      %w[light dark].each do |theme|
        page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])
        assert_no_overflow
        find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Customize layout"
        assert_selector "#project-customize:popover-open"
        assert_no_overflow
        within("#project-customize") { click_button "Close" }
      end
    end
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Customize layout"
    within("#project-customize") { click_button "Reset to default" }
    assert_selector ".project-overview > [data-layout-card]", count: 5
    assert_selector ".project-tabs-more"
    assert_no_selector ".overview-money, .overview-decisions"
    assert_not @project.reload.context.key?("layout")
  end

  test "drag and keyboard arrange cards save immediately and panel drag saves order" do
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Arrange cards"
    find("[data-layout-card='files'] .layout-card-handle").drag_to(find("[data-layout-card='tasks']"))
    assert_text "Layout saved."
    assert_equal "files", @project.reload.layout["cards"].first["key"]
    visit studio_project_path(@studio, @project)
    assert_equal "files", find(".project-overview > [data-layout-card]:first-child")["data-layout-card"]
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Arrange cards"
    find("[data-layout-card='files'] .layout-card-handle").send_keys(:arrow_down)
    assert_text "Layout saved."
    assert_equal "tasks", @project.reload.layout["cards"].first["key"]
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Customize layout"
    within "#project-customize" do
      find("[data-layout-kind='tabs'] [data-layout-key='files']").drag_to(find("[data-layout-kind='tabs'] [data-layout-key='tasks']"))
      find("[data-layout-kind='cards'] [data-layout-key='decisions']").drag_to(find("[data-layout-kind='cards'] [data-layout-key='tasks']"))
      find("input[aria-label='Show card Decisions']").set(true)
      click_button "Save layout"
    end
    assert_selector ".overview-decisions"
    assert_equal %w[home files tasks], @project.reload.layout["tabs"].first(3).map { |row| row["key"] }
    assert_equal "decisions", @project.layout["cards"].find { |row| row["visible"] }["key"]
  end

  test "template capture and browser creation inherit the customized layout" do
    find(".project-options summary").click unless has_selector?(".project-options[open]", wait: 0)
    click_button "Customize layout"
    within "#project-customize" do
      find("input[aria-label='Show card Decisions']").set(true)
      find("input[aria-label='Show card Conversations']").set(false)
      find("input[aria-label='Show tab Money']").set(false)
      click_button "Save layout"
    end
    assert_selector ".overview-decisions"
    layout = @project.reload.layout
    visit new_studio_template_path(@studio, project_id: @project.id)
    fill_in "Name", with: "Release layout"
    click_button "Save template"
    click_link "Use Release layout"
    fill_in "Project name", with: "Next release"
    click_button "Create project"
    assert_selector "h1", text: "Next release"
    assert_selector ".overview-decisions", text: "0 active decisions"
    assert_no_selector ".overview-conversations"
    fresh = @studio.projects.find_by!(title: "Next release")
    assert_equal layout, fresh.layout
    assert_predicate fresh.mission, :blank?
    assert_nil fresh.budget_amount
    assert_empty fresh.decisions
  end

  private
    def assert_no_overflow
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    end
end
