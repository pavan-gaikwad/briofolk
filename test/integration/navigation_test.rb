require "test_helper"

class NavigationTest < ActionDispatch::IntegrationTest
  test "global destinations live in the sidebar while contextual navigation remains available" do
    studio = Studio.create!(name: "Fieldwork")
    studio.memberships.create!(user: users(:one))
    client = studio.clients.create!(name: "North House")
    person = studio.people.create!(name: "Asha", email_address: "asha@example.test")
    project = studio.projects.create!(title: "Autumn release")
    child = studio.projects.create!(title: "Artwork", parent: project)
    sign_in_as users(:one)

    hubs = [ studio_projects_path(studio), studio_messages_path(studio), studio_files_path(studio) ]
    [ *hubs, studio_path(studio), edit_studio_path(studio), studio_clients_path(studio),
      new_studio_client_path(studio), studio_client_path(studio, client),
      studio_people_path(studio), new_studio_person_path(studio), studio_person_path(studio, person),
      studio_templates_path(studio), new_studio_template_path(studio), new_studio_project_path(studio),
      studio_project_path(studio, project), studio_notifications_path(studio) ].each do |path|
      get path
      assert_response :success
      assert_select ".app-sidebar > summary img[src='/briofolk-mark.svg']", count: 1
      assert_select ".workspace-toolbar .wordmark", count: 0
      assert_select "#primary-navigation a[href=?]", studio_notifications_path(studio), count: 0
      hubs.each do |hub|
        assert_select "#primary-navigation a[href=?]", hub, count: 1
        assert_select "#primary-navigation a[aria-current='page'][href=?]", hub, count: path == hub ? 1 : 0
      end
      assert_select ".sidebar-account button[aria-label='Account menu']", count: 1
      assert_select "main .breadcrumbs", count: 0
      assert_select "a[href=?]", edit_studio_path(studio), count: 1
      assert_select "#account-menu a[href=?]", studios_path, count: 0
      assert_select ".workspace-toolbar a[aria-label='Notifications (0)']", count: 1
    end

    assert_select "#primary-navigation .sidebar-group:first-child a.sidebar-link" do |links|
      assert_equal [ "Home", "My tasks", "Projects", "Messages", "Files" ], links.map { |link| link["title"] }
    end

    get studio_project_path(studio, child)
    assert_select ".breadcrumbs a[href=?]", studio_project_path(studio, project)
    assert_select "nav[aria-label='Project sections'] a", count: 8
    get edit_studio_client_path(studio, client)
    assert_select ".breadcrumbs a[href=?]", studio_client_path(studio, client)
    get edit_studio_person_path(studio, person)
    assert_select ".breadcrumbs a[href=?]", studio_person_path(studio, person)
    client.update!(archived_at: Time.current)
    get studio_client_path(studio, client)
    assert_select ".breadcrumbs a[href=?]", studio_clients_path(studio, filter: "archived")
  end
end
