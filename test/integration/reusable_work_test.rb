require "test_helper"

class ReusableWorkRequestsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Our studio")
    @studio.memberships.create!(user: users(:one))
    @foreign = Studio.create!(name: "Private studio")
    Template.install_starters!
    @song = Template.find_by!(key: "song", studio_id: nil)
    sign_in_as users(:one)
  end

  # @covers REUSABLE_WORK.library
  # @covers REUSABLE_WORK.starters
  test "studio template CRUD is scoped and stale edits fail" do
    get studio_templates_path(@studio)
    assert_response :success
    get studio_templates_path(@foreign)
    assert_response :not_found
    get edit_studio_template_path(@studio, @song)
    assert_response :not_found
    post studio_templates_path(@studio), params: { template: fields }
    assert_response :redirect
    template = @studio.templates.last
    assert template
    patch studio_template_path(@studio, template), params: { template: fields.merge(name: "Revised", lock_version: template.lock_version) }
    assert_response :redirect
    patch studio_template_path(@studio, template), params: { template: fields.merge(name: "Stale", lock_version: template.lock_version) }
    assert_response :unprocessable_entity
    assert_equal "Revised", template.reload.name
    post studio_templates_path(@studio), params: { template: fields.merge(name: "") }
    assert_response :unprocessable_entity
    get new_studio_template_path(@studio, project_id: @foreign.projects.create!(title: "Secret").id)
    assert_response :not_found
    delete session_path
    get studio_templates_path(@studio)
    assert_redirected_to new_session_path
  end

  # @covers REUSABLE_WORK.starters
  test "agency choices lead the picker and a new project offers agency role examples" do
    get new_studio_project_path(@studio)
    assert_select ".template-choice .section-label" do |categories|
      assert_equal Array.new(5, "Agency"), categories.first(5).map(&:text)
    end
    starter = Template.find_by!(studio_id: nil, key: "retainer")
    get new_studio_project_path(@studio, template_id: starter.id)
    assert_select "textarea[name=phase_names]", text: /Kickoff & priorities/
    post studio_projects_path(@studio), params: { template_id: starter.id, phase_names: starter.phases_text, project: { title: "June retainer" } }
    project = @studio.projects.find_by!(title: "June retainer")
    assert_redirected_to studio_project_path(@studio, project)
    get new_studio_project_engagement_path(@studio, project)
    assert_select "input[name='engagement[role]'][placeholder=?]", "Brand designer, copywriter, or client reviewer"
  end

  # @covers REUSABLE_WORK.nesting
  # @covers REUSABLE_WORK.context
  test "nested form validates references counts cycles and context" do
    foreign_template = @foreign.templates.create!(key: "private", name: "Private", category: "Studio", structure: @song.structure)
    child = { template_id: @song.id, title: "Song", count: "2", release_managed_by_parent: "1" }
    post studio_projects_path(@studio), params: { template_id: Template.find_by!(key: "album", studio_id: nil).id, phase_names: "Writing", project: { title: "EP" }, children: { "0" => child } }
    assert_response :redirect
    parent = @studio.projects.find_by!(title: "EP")
    assert_equal 2, parent.children.count
    get work_studio_project_path(@studio, parent)
    assert_select "a", text: "Song 1"
    patch studio_project_path(@studio, parent), params: { project: { tags_text: "EP, Music" }, field_values: { "Format" => "Vinyl", "Secret" => "ignored" } }
    assert_response :redirect
    assert_equal({ "Format" => "Vinyl" }, parent.reload.context["values"])
    assert_no_difference "Project.count" do
      [ "-1", "11", "1.5" ].each do |count|
        post studio_projects_path(@studio), params: { template_id: Template.find_by!(key: "album", studio_id: nil).id, phase_names: "Writing", project: { title: "Fail" }, children: { "0" => child.merge(count: count) } }
        assert_response :unprocessable_entity
      end
      post studio_projects_path(@studio), params: { template_id: Template.find_by!(key: "album", studio_id: nil).id, phase_names: "Writing", project: { title: "Fail" }, children: { "0" => child.merge(template_id: foreign_template.id) } }
      assert_response :not_found
    end
    post studio_templates_path(@studio), params: { template: fields }
    template = @studio.templates.last
    patch studio_template_path(@studio, template), params: { template: fields, children: { "0" => child.merge(template_id: template.id) } }
    assert_response :unprocessable_entity
    assert_empty template.reload.child_recipes
  end

  # @covers REUSABLE_WORK.nesting
  test "explicit no overrides template subprojects and submitted recipes" do
    album = Template.find_by!(key: "album", studio_id: nil)
    assert_difference "Project.count", 1 do
      post studio_projects_path(@studio), params: { template_id: album.id, subprojects: "no", project: { title: "One project" }, children: { "0" => { template_id: @song.id, count: "2" } } }
      assert_response :redirect
    end
    assert_empty @studio.projects.find_by!(title: "One project").children
    post studio_projects_path(@studio), params: { template_id: album.id, subprojects: "yes", project: { title: "" }, children: { "0" => { template_id: @song.id, title: "Song", count: "2" } } }
    assert_response :unprocessable_entity
    assert_select "input#subprojects_yes[checked]"
    assert_select "select#children_0_count option[selected]", text: "2"
  end

  private
    def fields
      { name: "Studio song", category: "Music", phases_text: "Write\nMix", milestones_text: "Ready", deliverables_text: "Master" }
    end
end
