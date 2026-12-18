require "application_system_test_case"

# @covers WORKSPACE_SEARCH.query
class WorkspaceSearchJourneyTest < ApplicationSystemTestCase
  test "the studio search panel groups matches under the toolbar field" do
    studio = Studio.create!(name: "Fieldwork Studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "Autumn campaign")
    project.tasks.create!(title: "Autumn edit", description: "Picture lock")
    studio.clients.create!(name: "Autumn Client")
    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_selector "h1", text: studio.name
    assert_selector ".studio-search input[name='q']"
    visit studios_path
    assert_no_selector ".studio-search"
    visit pricing_path
    assert_no_selector ".studio-search"
    visit studio_path(studio)
    page.execute_script("const input = document.querySelector('.studio-search input'); input.value = 'Autumn'; input.dispatchEvent(new Event('input', { bubbles: true }))")
    assert_selector ".studio-search-panel h2", text: "Projects"
    assert_selector ".studio-search-panel a", text: "Autumn campaign"
    assert_selector ".studio-search-panel h2", text: "Tasks"
    assert_selector ".studio-search-panel a", text: "Autumn edit"
    assert_selector ".studio-search-panel h2", text: "Clients"
    page.execute_script("document.querySelector('.studio-search-panel a').click()")
    assert_selector "h1", text: "Autumn campaign"
  end
end
