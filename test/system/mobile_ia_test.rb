require "application_system_test_case"

# @covers STUDIO_FOUNDATION.shell
# @covers PROJECT_WORK.structure
# @covers GUEST_COLLABORATION.sharing
# @covers GUEST_COLLABORATION.conversations
class MobileIaTest < ApplicationSystemTestCase
  test "mobile IA delivers 9-10 tasks per screen and 5-tab navigation while keeping desktop untouched" do
    studio = Studio.create!(name: "QuietDigital")
    studio.memberships.create!(user: users(:one), default_studio: true)
    studio.memberships.create!(user: users(:two), display_name: "Mira Rao")
    person_one = studio.people.find_by!(user: users(:one))
    project = studio.projects.create!(title: "Briofolk Mobile", icon: "code")
    second_project = studio.projects.create!(title: "Sleeve & Print", icon: "palette")

    12.times do |i|
      project.tasks.create!(
        title: "Mobile density task #{i + 1} with long descriptive title for truncation",
        assignee: person_one,
        target_on: studio.today + (i % 5),
        plan_actor: users(:one)
      )
    end
    Comment.create!(project: project, commentable: project.tasks.first, user: users(:two), body: "Looks crisp on mobile.")
    Conversation.group_for(project).messages.create!(user: users(:two), body: "Ready for the afternoon build check.")

    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name

    # 1. Desktop (1440x900) remains 100% untouched: bento panels visible, mobile tabbar & quick trigger hidden
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 1440, height: 900, deviceScaleFactor: 1, mobile: false)
    visit studio_path(studio)
    assert_no_selector ".mobile-tabbar"
    assert_no_selector ".mobile-quick-trigger"
    assert_selector ".studio-home .projects-panel"
    assert_selector ".studio-home .studio-activity"

    # 2. Mobile (390x844 & 320x844): high-density Tasks screen (>= 9 tasks visible above bottom tabbar)
    [ [ 390, "light" ], [ 390, "dark" ], [ 320, "dark" ] ].each do |width, theme|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: 844, deviceScaleFactor: 1, mobile: true)
      page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: theme } ])

      visit studio_path(studio)
      assert_selector ".mobile-tabbar .mobile-tab", count: 5
      assert_selector ".mobile-tabbar .mobile-tab[aria-current='page']", text: "Tasks"
      assert_no_selector ".studio-home .projects-panel"
      assert_no_selector ".studio-home .studio-activity"
      assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth"), "Overflow at #{width}px #{theme}"

      page.all(".mobile-tabbar .mobile-tab, .mobile-quick-trigger").each do |target|
        assert page.evaluate_script("arguments[0].getBoundingClientRect().width >= 44 && arguments[0].getBoundingClientRect().height >= 44", target),
          "Mobile chrome target smaller than 44x44 at #{width}px"
      end

      if width == 390
        visible_above_tabbar = page.evaluate_script(<<~JS)
          (() => {
            const tabTop = document.querySelector('.mobile-tabbar').getBoundingClientRect().top;
            return [...document.querySelectorAll('.studio-task-list > li')].filter(li => {
              const rect = li.getBoundingClientRect();
              return rect.top >= 0 && rect.bottom <= tabTop + 2;
            }).length;
          })()
        JS
        assert_operator visible_above_tabbar, :>=, 9, "Expected at least 9 tasks visible above the fold on 390x844, got #{visible_above_tabbar}"
      end
    end

    # 3. Interactive mobile flow across [+] Quick Actions and all 5 bottom tabs at 390x844
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    visit studio_path(studio)

    find("button[aria-label='Quick actions']").click
    assert_selector "#mobile-quick-add:popover-open"
    within("#mobile-quick-add") do
      fill_in "New task", with: "Quick mobile sheet task"
      select "Sleeve & Print", from: "Project"
      click_button "Add task"
    end
    visit studio_path(studio, tasks_view: "open")
    assert_selector ".studio-task-list", text: "Quick mobile sheet task"

    # Projects tab -> tap project -> lands directly on Project Tasks (work_studio_project_path)
    within(".mobile-tabbar") { click_link "Projects" }
    assert_selector ".mobile-tabbar .mobile-tab[aria-current='page']", text: "Projects"
    assert_current_path studio_projects_path(studio)
    click_link "Briofolk Mobile"
    assert_current_path work_studio_project_path(studio, project)
    assert_selector ".project-surface .project-tabs a[aria-current='page']", text: "Tasks"
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")

    # Files tab -> upload a link and a file -> verify 1-tap actions
    within(".mobile-tabbar") { click_link "Files" }
    assert_selector ".mobile-tabbar .mobile-tab[aria-current='page']", text: "Files"
    assert_current_path studio_files_path(studio)
    Tempfile.create([ "mobile-spec", ".txt" ]) do |temp|
      temp.write("mobile spec notes")
      temp.flush
      within(".studio-file-composer") do
        select "Briofolk Mobile", from: "Share to project"
        attach_file "studio-artifact-files", temp.path, make_visible: true
        fill_in "links", with: "https://example.com/mobile-prototype"
        click_button "Add to project"
      end
    end
    assert_selector ".studio-file-rows", text: File.basename(Artifact.where(owner: project).joins(:file_attachment).last.file.filename.to_s)
    assert_selector ".studio-file-rows", text: "https://example.com/mobile-prototype"
    assert page.evaluate_script("document.documentElement.scrollWidth <= innerWidth")

    # Messages tab -> unified studio threads -> tap into live thread
    within(".mobile-tabbar") { click_link "Messages" }
    assert_selector ".mobile-tabbar .mobile-tab[aria-current='page']", text: "Messages"
    assert_current_path studio_messages_path(studio)
    assert_selector ".studio-thread-list", text: "Ready for the afternoon build check."
    assert_selector ".studio-thread-list", text: "Looks crisp on mobile."
    find(".studio-thread-link", text: "Ready for the afternoon build check.").click
    assert_current_path studio_project_conversations_path(studio, project)

    # Inbox tab -> Updates & Activity sub-tabs
    within(".mobile-tabbar") { click_link "Inbox" }
    assert_selector ".mobile-tabbar .mobile-tab[aria-current='page']", text: "Inbox"
    assert_current_path studio_notifications_path(studio)
    within(".inbox-subtabs") { click_link "Activity" }
    assert_selector "h1", text: "Activity"
    assert_selector ".activity-list", text: "Briofolk Mobile"
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end
end
