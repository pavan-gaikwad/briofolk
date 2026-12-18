require "test_helper"

class DecisionsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Decision studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "River")
    sign_in_as users(:one)
  end

  test "add update comment override archive and restore preserve history" do
    post studio_project_decisions_path(@studio, @project), params: { decision: { statement: "Release in October" } }
    decision = @project.decisions.last
    assert_redirected_to studio_project_decision_path(@studio, @project, decision)
    assert_nil decision.source
    get studio_project_decision_path(@studio, @project, decision)
    assert_response :success
    patch studio_project_decision_path(@studio, @project, decision), params: { statement: "Release in November", reason: "Allow another mix review", lock_version: decision.lock_version }
    assert_response :redirect
    assert_equal "Release in November", decision.reload.statement
    assert_equal "Release in October", decision.decision_changes.last.previous_statement
    post comment_studio_project_decision_path(@studio, @project, decision), params: { comment: { body: "The team has confirmed." } }
    assert_equal "The team has confirmed.", decision.comments.last.body
    get studio_project_path(@studio, @project)
    assert_response :success
    assert_includes response.body, "The team has confirmed."

    assert_difference "Decision.count", 1 do
      post override_studio_project_decision_path(@studio, @project, decision), params: { statement: "Release singles instead", reason: "The audience research changed our plan", lock_version: decision.lock_version }
      assert_response :redirect
    end
    assert_equal "superseded", decision.reload.status
    replacement = decision.superseded_by
    assert_equal "Release singles instead", replacement.statement
    get studio_project_decisions_path(@studio, @project)
    assert_select ".decision-row", text: /Release singles instead/
    assert_select ".decision-row", text: /Release in November/, count: 0
    get studio_project_decisions_path(@studio, @project, status: "all")
    assert_select ".decision-row", count: 2
    patch archive_studio_project_decision_path(@studio, @project, replacement), params: { reason: "Project put on hold", lock_version: replacement.lock_version }
    assert_equal "archived", replacement.reload.status
    patch restore_studio_project_decision_path(@studio, @project, replacement), params: { reason: "Project resumed", lock_version: replacement.lock_version }
    assert_equal "active", replacement.reload.status
    assert_equal %w[archived restored], replacement.decision_changes.order(:id).pluck(:action)
    get studio_project_decision_path(@studio, @project, decision)
    assert_response :success
    assert_select "a", text: "View replacement"
    assert_includes response.body, "Allow another mix review"
  end

  test "changes require reasons respect stale versions and isolate projects" do
    decision = @project.decisions.create!(statement: "Keep the quiet ending", user: users(:one))
    assert_no_difference [ "Decision.count", "DecisionChange.count" ] do
      post override_studio_project_decision_path(@studio, @project, decision), params: { statement: "New ending", reason: "", lock_version: 0 }
      assert_response :unprocessable_entity
    end
    assert_equal "active", decision.reload.status
    assert_nil decision.superseded_by
    patch studio_project_decision_path(@studio, @project, decision), params: { statement: "Longer ending", reason: "Review notes", lock_version: 0 }
    assert_response :redirect
    patch archive_studio_project_decision_path(@studio, @project, decision), params: { reason: "Stale attempt", lock_version: 0 }
    assert_response :conflict
    assert_equal "active", decision.reload.status
    other = @studio.projects.create!(title: "Other project")
    patch archive_studio_project_decision_path(@studio, other, decision), params: { reason: "Wrong project", lock_version: decision.lock_version }
    assert_response :not_found
    post comment_studio_project_decision_path(@studio, other, decision), params: { comment: { body: "Wrong project" } }
    assert_response :not_found
  end
end
