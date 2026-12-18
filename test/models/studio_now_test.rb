require "test_helper"

class StudioNowTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Now studio")
    @actor = users(:one)
    @studio.memberships.create!(user: @actor)
    @project = @studio.projects.create!(title: "River", status: "active")
  end

  # @covers STUDIO_NOW.dependencies
  # @covers STUDIO_NOW.impact
  test "dependencies reject cycles and keep removal history while completion unblocks" do
    mix = @project.deliverables.create!(title: "Mix")
    master = @project.phases.create!(title: "Master")
    release = @project.milestones.create!(title: "Release")
    edge = link(mix, master)
    link(master, release)
    [ [ mix, mix ], [ mix, master ], [ release, mix ] ].each do |source, target|
      assert_raises(ActiveRecord::RecordInvalid) { link(source, target) }
    end
    assert_raises(ActiveRecord::RecordInvalid) { link(mix, release, explanation: "x" * 501) }
    foreign = Studio.create!(name: "Other").projects.create!(title: "Hidden").phases.create!(title: "Private")
    assert_raises(ActiveRecord::RecordInvalid) { link(foreign, master) }
    assert_equal [ master.id, release.id ].sort, StudioNow.new(@studio).groups[:attention].map { |row| row[:item].id }.sort
    mix.update!(status: "approved")
    assert_not StudioNow.new(@studio).groups[:attention].any? { |row| row[:item] == master }
    edge.remove!(actor: @actor)
    removed_at = edge.reload.removed_at
    edge.remove!(actor: users(:two))
    assert_equal removed_at, edge.reload.removed_at
    assert_equal @actor, edge.removed_by
    assert_equal @actor, edge.user
    assert_equal mix, edge.prerequisite
    assert link(mix, master).persisted?
    note = ImpactNote.create!(project: @project, subject: master, user: @actor, body: "Confirm the mastering session if the mix moves.")
    assert_equal @actor, note.user
    assert_raises(ActiveRecord::ReadOnlyRecord) { note.update!(body: "Overwrite") }
    [ "", "x" * 1001 ].each do |body|
      assert_not ImpactNote.new(project: @project, subject: master, user: @actor, body: body).valid?
    end
  end

  # @covers STUDIO_NOW.attention
  test "attention combines reasons clients sessions and money without copying records" do
    travel_to Time.utc(2026, 9, 8, 12) do
      mix = @project.deliverables.create!(title: "Mix", status: "submitted", target_on: Date.current - 1, plan_actor: @actor)
      master = @project.phases.create!(title: "Master", status: "active", starts_on: Date.current + 1, plan_actor: @actor)
      link(mix, master)
      @project.phases.create!(title: "Writing", status: "active")
      @project.milestones.create!(title: "Launch", target_on: Date.current, plan_actor: @actor)
      2.times do |i|
        person = @studio.people.create!(name: "Client #{i}", email_address: "client#{i}@example.test")
        engagement = @project.engagements.create!(person: person, kind: "client", role: "Review", starts_on: Date.current + 2, session_details: "Listening session", access_until: 2.weeks.from_now)
        engagement.deliverable_shares.create!(deliverable: mix)
      end
      closed = @project.engagements.last
      closed.close!
      completed = @studio.projects.create!(title: "Finished", status: "complete")
      completed.phases.create!(title: "Ignore", status: "active")
      cost = completed.money_entries.create!(title: "Unpaid", committed_amount: 100, due_on: Date.current, actor: @actor)
      income = completed.money_entries.create!(title: "Receipt", direction: "income", committed_amount: 200, due_on: Date.current - 1, actor: @actor)
      now = StudioNow.new(@studio)
      assert_equal 1, now.groups[:reviews].size
      assert_equal mix, now.groups[:reviews].first[:item]
      assert now.groups[:reviews].first[:reasons].join.include?("Client 0")
      assert_not now.groups[:reviews].first[:reasons].join.include?("Client 1")
      assert now.groups[:reviews].first[:reasons].join.include?("overdue")
      assert_equal [ master ], now.groups[:attention].map { |row| row[:item] }
      assert_equal 1, now.groups[:activity].size
      assert_equal 1, now.groups[:upcoming].size
      assert_equal 1, now.groups[:sessions].size
      assert_equal [ cost, income ].sort_by(&:id), now.groups[:money].map { |row| row[:item] }.sort_by(&:id)
      assert_empty StudioNow.new(@studio, project: @project).groups[:money]
      cost.settle!({ amount: 100, occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor)
      assert_equal [ income ], StudioNow.new(@studio).groups[:money].map { |row| row[:item] }
    end
  end

  # @covers STUDIO_FOUNDATION.calendar
  # @covers MONEY_TRACKING.settlements
  # @covers STUDIO_NOW.calendar
  test "studio calendar controls midnight and settlement dates without shifting targets" do
    travel_to Time.utc(2026, 9, 8, 0, 30) do
      target = Date.new(2026, 9, 7)
      milestone = @project.milestones.create!(title: "Review", target_on: target, plan_actor: @actor)
      assert_equal 1, StudioNow.new(@studio).groups[:attention].size
      @studio.update!(time_zone: "Pacific Time (US & Canada)")
      assert_equal target, @studio.today
      assert_empty StudioNow.new(@studio).groups[:attention]
      assert_equal 1, StudioNow.new(@studio).groups[:upcoming].size
      assert_equal target, milestone.reload.target_on
      entry = @project.money_entries.create!(title: "Fee", committed_amount: 100, due_on: target, actor: @actor)
      assert entry.due?
      assert_raises(ActiveRecord::RecordInvalid) { entry.settle!({ amount: 50, occurred_on: Date.new(2026, 9, 8), request_key: SecureRandom.uuid }, actor: @actor) }
      @studio.update!(time_zone: "UTC")
      entry.reload
      assert entry.settle!({ amount: 50, occurred_on: Date.new(2026, 9, 8), request_key: SecureRandom.uuid }, actor: @actor).persisted?
      assert_not @studio.update(time_zone: "")
      assert_not @studio.update(time_zone: "Mars/Olympus")
      assert_equal "UTC", @studio.reload.time_zone
    end
  end

  private
    def link(source, target, **attributes)
      WorkDependency.create!(studio: @studio, prerequisite: source, dependent: target, user: @actor, **attributes)
    end
end
