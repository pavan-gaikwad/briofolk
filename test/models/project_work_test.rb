require "test_helper"

class ProjectWorkTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Test studio")
    @actor = users(:one)
    @studio.memberships.create!(user: @actor)
    Template.install_starters!
    @song = Template.find_by!(key: "song", studio_id: nil)
  end

  # @covers PROJECT_WORK.templates
  test "three independent instances and failed creation rolls back" do
    projects = %w[River Window Blue].map { |title| song(title) }
    assert projects.all?(&:persisted?)
    assert_equal [ 5, 5, 5 ], projects.map { |project| project.phases.count }
    projects.first.phases.first.update!(title: "New writing")
    @song.update!(structure: @song.structure.merge("phases" => [ "Idea" ]))
    assert_equal "Writing", projects.second.phases.first.title
    assert_equal "Writing", projects.third.phases.first.title
    assert_no_difference [ "Project.count", "Phase.count", "Milestone.count", "Deliverable.count" ] do
      assert_not song("").persisted?
      assert_not song("Invalid phases", phases: ("Long\n" * 31)).persisted?
      @song.update_column(:structure, { "phases" => [], "milestones" => [ "" ], "deliverables" => [] })
      assert_not song("Invalid structure").persisted?
    end
    blank = Template.find_by!(key: "blank").instantiate(studio: @studio, attributes: { title: "Notebook" }, phase_names: "", actor: @actor)
    assert blank.persisted?
    assert_empty blank.phases
    assert_empty blank.milestones
    assert_empty blank.deliverables
  end

  # @covers PROJECT_WORK.mission
  test "criteria retain checks only for unchanged text and reject invalid fields" do
    project = song("River")
    project.update!(done_when_text: "Master approved\nArtwork delivered")
    project.done_when.first["done"] = true
    project.save!
    project.update!(done_when_text: "Master approved\nArtwork ready")
    assert project.done_when.first["done"]
    assert_not project.done_when.second["done"]
    assert_not project.update(done_when_text: "Duplicate\nDuplicate")
    assert_not project.update(done_when_text: "a" * 201)
    project.reload
    assert_not project.update(status: "invented")
    assert_not project.update(mission: "a" * 4001)
  end

  # @covers PROJECT_WORK.hierarchy
  test "reparenting and detaching preserve work while cycles and cross studio parents fail" do
    parent = song("EP")
    child = song("River")
    phase_id = child.phases.first.id
    child.update!(parent: parent)
    assert_not parent.update(parent: child)
    parent.reload
    assert_not parent.update(parent: parent)
    foreign = Studio.create!(name: "Other").projects.create!(title: "Private")
    assert_not child.update(parent: foreign)
    child.reload.update!(parent: nil)
    assert_equal phase_id, child.reload.phases.first.id
    assert_nil child.parent_id
  end

  # @covers PROJECT_WORK.history
  # @covers PROJECT_WORK.structure
  test "dates preserve actor history atomically and validate actual and planned dates" do
    project = song("River")
    [ project, project.phases.first, project.milestones.first, project.deliverables.first ].each do |item|
      item.plan_actor = @actor
      item.update!(target_on: "2026-09-10")
      assert_equal [ nil, Date.new(2026, 9, 10), @actor.id ], item.date_changes.last.attributes.values_at("from_date", "to_date", "user_id")
      stale = item.class.find(item.id)
      stale.plan_actor = @actor
      assert_no_difference "PlanChange.count" do
        item.update!(target_on: "2026-09-10")
        assert_not item.update(target_on: "2026-02-30")
      end
      item.reload.update!(target_on: "2026-09-12")
      assert_raises(ActiveRecord::StaleObjectError) { stale.update!(target_on: "2026-09-13") }
      item.update!(target_on: nil)
      assert_equal [ Date.new(2026, 9, 12), nil ], item.date_changes.last.attributes.values_at("from_date", "to_date")
      assert_equal 3, item.date_changes.count
    end
    phase = project.phases.first
    phase.plan_actor = @actor
    assert_not phase.update(starts_on: "2026-09-12", target_on: "2026-09-10")
    phase.reload
    assert_not phase.update(position: -1)
    assert_not phase.update(status: "invented")
    milestone = project.milestones.first
    assert_no_difference "PlanChange.count" do
      milestone.update!(actual_on: "2026-09-14")
      assert_not milestone.update(actual_on: "nonsense")
    end
    Current.reset
    fresh = Project.find(project.id)
    assert_no_difference "PlanChange.count" do
      assert_not fresh.update(target_on: "2026-09-15")
    end
    assert_nil fresh.reload.target_on
  end

  private
    def song(title, phases: @song.structure["phases"].join("\n"))
      @song.instantiate(studio: @studio, attributes: { title: title }, phase_names: phases, actor: @actor)
    end
end
