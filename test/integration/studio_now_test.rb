require "test_helper"

class StudioNowRequestsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Studio Now")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "River")
    @mix = @project.deliverables.create!(title: "Mix", target_on: Date.current + 2, plan_actor: users(:one))
    @master = @project.phases.create!(title: "Master", starts_on: Date.current + 1, plan_actor: users(:one))
    @foreign = Studio.create!(name: "Private").projects.create!(title: "Secret")
    @private_work = @foreign.phases.create!(title: "Private phase")
    sign_in_as users(:one)
  end

  # @covers STUDIO_NOW.dependencies
  # @covers STUDIO_NOW.impact
  test "dependency and observation routes retain context and reject foreign resources" do
    post dependency_path, params: { prerequisite: "deliverables:#{@mix.id}", explanation: "Master needs the final mix" }
    assert_response :redirect
    edge = WorkDependency.last
    follow_redirect!
    assert_select "h2", text: "Dependencies"
    assert_select "p", text: "Waiting on this work"
    get studio_project_edit_work_item_path(@studio, @project, kind: "deliverables", id: @mix.id)
    follow_redirect!
    assert_select "p", text: /Planned-date conflict/
    assert_select "h2", text: "Planned date history"
    assert_no_difference "WorkDependency.count" do
      [ "phases:#{@private_work.id}", "users:1", "phases:9999999" ].each do |value|
        post dependency_path, params: { prerequisite: value }
        assert_response :not_found
      end
      post dependency_path, params: { prerequisite: "deliverables:#{@mix.id}" }
      assert_response :unprocessable_entity
    end
    note_path = studio_project_work_impact_notes_path(@studio, @project, kind: "phases", id: @master.id)
    assert_no_difference "ImpactNote.count" do
      post note_path, params: { body: "" }
      assert_response :unprocessable_entity
      post note_path, params: { body: "x" * 1001 }
      assert_response :unprocessable_entity
    end
    post note_path, params: { body: "Confirm the session with the engineer." }
    assert_response :redirect
    follow_redirect!
    assert_select "li", text: /Confirm the session with the engineer.*Mira/m
    delete studio_project_work_dependency_path(@studio, @project, kind: "deliverables", id: @mix.id, dependency_id: edge.id)
    assert_response :not_found
    delete studio_project_work_dependency_path(@studio, @project, kind: "phases", id: @master.id, dependency_id: edge.id)
    assert_response :redirect
    assert edge.reload.removed_at
    get studio_project_edit_work_item_path(@studio, @project, kind: "phases", id: @master.id)
    follow_redirect!
    assert_select "p", text: /Removed by Mira/
    get studio_project_edit_work_item_path(@studio, @foreign, kind: "phases", id: @private_work.id)
    assert_response :not_found
  end

  # @covers STUDIO_NOW.calendar
  test "studio activity is private and settings validate calendar" do
    23.times { |i| @project.deliverables.create!(title: "Late #{i}", target_on: Date.current - 1, plan_actor: users(:one)) }
    get studio_path(@studio)
    assert_response :success
    assert_select ".studio-activity > .activity-list > .activity-card", count: 5
    assert_select "details.activity-more li", minimum: 1
    assert_no_match "Secret", response.body
    assert_select ".activity-day h3", minimum: 1
    get studio_path(@studio), params: { activity_filter: "does not exist" }
    assert_select ".activity-card", count: 0
    assert_select ".activity-empty", text: /No activity matches/
    get studio_path(@studio), params: { activity_filter: "River" }
    assert_select ".activity-card", minimum: 1
    events = StudioActivity.for(@studio)
    assert_equal events.map(&:at).sort.reverse, events.map(&:at)
    assert_equal [ @project.id ], events.map { |event| event.project.id }.uniq
    assert_no_match "Private phase", response.body
    get studio_path(@foreign.studio)
    assert_response :not_found
    patch studio_path(@studio), params: { studio: { time_zone: "Mars/Olympus" } }
    assert_response :unprocessable_entity
    assert_equal "UTC", @studio.reload.time_zone
    patch studio_path(@studio), params: { studio: { time_zone: "Chennai" } }
    assert_response :redirect
    get studio_path(@studio)
    assert_select "small", text: /Chennai/
    delete session_path
    get studio_path(@studio)
    assert_redirected_to new_session_path
  end

  private
    def dependency_path
      studio_project_work_dependencies_path(@studio, @project, kind: "phases", id: @master.id)
    end
end
