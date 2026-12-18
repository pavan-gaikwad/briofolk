require "test_helper"

# @covers PROJECT_WORK.templates
class ProjectIconsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Icon studio")
    @studio.memberships.create!(user: users(:one))
    Template.install_starters!
    @template = Template.find_by!(key: "song", studio_id: nil)
    sign_in_as users(:one)
  end

  test "create and edit merge icon and field values and render the identity everywhere" do
    get new_studio_project_path(@studio, template_id: @template.id)
    assert_select 'input[name="project[icon]"][value=music][checked]'
    post studio_projects_path(@studio), params: { template_id: @template.id, phase_names: "", project: { title: "Identity", icon: "sparkle" } }
    project = @studio.projects.find_by!(title: "Identity")
    assert_equal "sparkle", project.icon
    layout = project.layout
    project.update!(context: project.context.merge("layout" => layout))
    patch studio_project_path(@studio, project), params: { project: { icon: "camera" }, field_values: { "Format" => "Print" } }
    assert_redirected_to studio_project_path(@studio, project)
    assert_equal "camera", project.reload.icon
    assert_equal "Print", project.context.fetch("values")["Format"]
    assert_equal layout, project.context["layout"]
    assert_includes project.context["fields"], "Audience"
    patch studio_project_path(@studio, project), params: { project: { title: "Identity revised" }, field_values: { "Format" => "Digital" } }
    assert_equal "camera", project.reload.icon
    get studio_project_path(@studio, project)
    assert_select '.project-icon-badge use[href$="#camera-bold"]'
    assert_select '.sidebar-projects use[href$="#camera-fill"]'
    get studio_path(@studio)
    assert_select '.compact-project .project-monogram use[href$="#camera-bold"]'
    assert_select "#primary-navigation a", text: "Inbox", count: 0
    assert_select ".toolbar-updates a", count: 2
    assert_select 'section[aria-label="Tasks across projects"] h2', text: "Tasks across projects"
    get studio_tasks_path(@studio)
    assert_select 'section[aria-label="My tasks"]'
  end
end
