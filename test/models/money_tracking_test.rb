require "test_helper"

class MoneyTrackingTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Money studio")
    @actor = users(:one)
    @project = @studio.projects.create!(title: "River")
  end

  # @covers MONEY_TRACKING.lines
  # @covers MONEY_TRACKING.settlements
  test "partial payments retries and reversals preserve exact balances" do
    entry = cost(@project, "10000")
    first = entry.settle!({ amount: "4000", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor)
    assert_equal 6000, entry.outstanding
    assert_equal first, entry.settle!({ amount: "4000", occurred_on: Date.current, request_key: first.request_key }, actor: @actor)
    assert_equal 1, entry.settlements.count
    assert_raises(ActiveRecord::RecordInvalid) { entry.settle!({ amount: "5000", occurred_on: Date.current, request_key: first.request_key }, actor: @actor) }
    assert_raises(ActiveRecord::RecordInvalid) { entry.settle!({ amount: "6000.01", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor) }
    entry.settle!({ amount: "6000", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor)
    assert_equal 0, entry.outstanding
    2.times { entry.reverse!(first, actor: @actor, reason: "Entered twice in source records") }
    assert_equal 4000, entry.outstanding
    assert_equal "Entered twice in source records", first.reload.reversal_reason
    assert_equal 2, entry.settlements.count
    assert_not entry.update(committed_amount: "5000", change_note: "Wrong reduction")
    assert_equal 10000, entry.reload.committed_amount
    stale = MoneyEntry.find(entry.id)
    entry.update!(committed_amount: "12000", change_note: "Expanded scope")
    stale.actor = @actor
    assert_raises(ActiveRecord::StaleObjectError) { stale.update!(committed_amount: "13000", change_note: "Stale estimate") }
    assert_equal [ "10000.0", "12000.0" ], entry.money_changes.last.details["committed_amount"]
  end

  # @covers MONEY_TRACKING.lines
  # @covers MONEY_TRACKING.currency
  test "engagement agreement remains the one commitment and cannot fall below settled" do
    person = @studio.people.create!(name: "Guest", email_address: "money@example.test")
    engagement = @project.engagements.create!(person: person, role: "Vocals", agreed_amount: "10000", access_until: 1.day.from_now)
    entry = engagement.money_entry
    assert_equal 1, @project.money_entries.count
    assert_nil entry.committed_amount
    assert_equal 10000, entry.committed_value
    entry.settle!({ amount: "4000", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor)
    engagement.money_actor = @actor
    assert_not engagement.update(agreed_amount: "3000", money_note: "Too low")
    engagement.reload
    assert_not engagement.update(agreed_amount: "11000", money_note: "")
    engagement.reload.update!(agreed_amount: "11000", money_note: "Extra take")
    assert_equal 11000, entry.reload.committed_value
    assert_equal 7000, entry.outstanding
    assert_equal 1, @project.money_entries.count
    assert_equal 11000, MoneyOverview.new(@project.money_entries).totals[:committed]
    assert_not @studio.update(currency: "EUR")
    assert_not engagement.update(currency: "EUR")
    entry.actor = @actor
    assert_not entry.update(committed_amount: "100", change_note: "Duplicate source")
    other = Studio.create!(name: "Fresh", currency: "USD")
    assert other.update(currency: "EUR")
    assert_not other.update(currency: "ZZZ")
  end

  # @covers MONEY_TRACKING.rollups
  # @covers MONEY_TRACKING.ui
  test "three level rollups move without duplication and completed projects receive income" do
    child = @studio.projects.create!(title: "Song", parent: @project)
    grandchild = @studio.projects.create!(title: "Video", parent: child)
    cost(@project, "2000")
    cost(child, "10000")
    cost(grandchild, "1000")
    assert_equal 2000, overview(@project).totals[:committed]
    assert_equal 13000, overview(@project, true).totals[:committed]
    new_parent = @studio.projects.create!(title: "New EP")
    child.update!(parent: new_parent)
    assert_equal 2000, overview(@project, true).totals[:committed]
    assert_equal 11000, overview(new_parent, true).totals[:committed]
    child.update!(status: "complete")
    income = child.money_entries.create!(title: "License", direction: "income", committed_amount: "15000", actor: @actor)
    income.settle!({ amount: "15000", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor)
    assert_equal "complete", child.reload.status
    totals = overview(new_parent, true).totals
    assert_equal 15000, totals[:received]
    assert_equal(-4000, totals[:recover])
  end

  # @covers MONEY_TRACKING.lines
  # @covers MONEY_TRACKING.settlements
  test "invalid precision dates values and missing actors leave no settlement" do
    entry = cost(@project, "1.00")
    %w[-1 0 0.001 abc 10000000000].each do |amount|
      assert_raises(ActiveRecord::RecordInvalid) { entry.settle!({ amount: amount, occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor) }
    end
    [ "2026-02-30", "nonsense", Date.tomorrow ].each do |date|
      assert_raises(ActiveRecord::RecordInvalid) { entry.settle!({ amount: "0.1", occurred_on: date, request_key: SecureRandom.uuid }, actor: @actor) }
    end
    assert_raises(ActiveRecord::RecordInvalid) { entry.settle!({ amount: "0.1", occurred_on: Date.current, request_key: "bad" }, actor: @actor) }
    assert_raises(ActiveRecord::RecordInvalid) { entry.settle!({ amount: "0.1", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: nil) }
    assert_empty entry.reload.settlements
    entry.settle!({ amount: "0.1", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor)
    entry.settle!({ amount: "0.2", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: @actor)
    assert_equal BigDecimal("0.7"), entry.outstanding
    assert_not entry.update(due_on: "2026-02-30", change_note: "Invalid")
    assert_not entry.update(committed_amount: "1.001", change_note: "Invalid")
    assert_not entry.update(change_note: "")
  end

  private
    def cost(project, amount)
      project.money_entries.create!(title: "Production", planned_amount: amount, committed_amount: amount, actor: @actor)
    end

    def overview(project, nested = false)
      MoneyOverview.new(MoneyEntry.where(project_id: project.money_scope_ids(include_children: nested)).includes(:engagement, :settlements))
    end
end
