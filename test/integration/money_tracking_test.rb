require "test_helper"

class MoneyRequestsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Money studio")
    @studio.memberships.create!(user: users(:one))
    @project = @studio.projects.create!(title: "River")
    @other_studio = Studio.create!(name: "Hidden studio")
    @other = @other_studio.projects.create!(title: "Private project")
    @private_entry = @other.money_entries.create!(title: "Hidden money", committed_amount: "100", actor: users(:two))
    sign_in_as users(:one)
  end

  # @covers MONEY_TRACKING.lines
  # @covers MONEY_TRACKING.settlements
  # @covers MONEY_TRACKING.ui
  test "create settle correct and reject invalid edits" do
    post studio_project_money_entries_path(@studio, @project), params: { money_entry: { title: "Mix fee", planned_amount: "12000", committed_amount: "10000", due_on: Date.current } }
    assert_response :redirect
    entry = @project.money_entries.last
    get studio_project_money_entry_path(@studio, @project, entry)
    assert_response :success
    key = SecureRandom.uuid
    2.times do
      post settle_studio_project_money_entry_path(@studio, @project, entry), params: { settlement: { amount: "4000", occurred_on: Date.current, request_key: key } }
      assert_response :redirect
    end
    assert_equal 1, entry.settlements.count
    assert_equal 6000, entry.reload.outstanding
    post settle_studio_project_money_entry_path(@studio, @project, entry), params: { settlement: { amount: "6001", occurred_on: Date.current, request_key: SecureRandom.uuid } }
    assert_response :unprocessable_entity
    patch studio_project_money_entry_path(@studio, @project, entry), params: { money_entry: { committed_amount: "3000", change_note: "Too low", lock_version: entry.lock_version } }
    assert_response :unprocessable_entity
    patch studio_project_money_entry_path(@studio, @project, entry), params: { money_entry: { planned_amount: "14000", change_note: "Revised plan", lock_version: entry.lock_version } }
    assert_response :redirect
    patch studio_project_money_entry_path(@studio, @project, entry), params: { money_entry: { planned_amount: "15000", change_note: "Stale", lock_version: entry.lock_version } }
    assert_response :unprocessable_entity
    assert_includes response.body, "Reload"
    settlement = entry.settlements.first
    post reverse_studio_project_money_entry_path(@studio, @project, entry), params: { settlement_id: settlement.id, reason: "Wrong bank reference" }
    assert_response :redirect
    assert_equal 10000, entry.reload.outstanding
    get studio_project_money_entry_path(@studio, @project, entry)
    assert_includes response.body, "Wrong bank reference"
    assert_includes response.body, "Revised plan"
  end

  # @covers MONEY_TRACKING.rollups
  # @covers MONEY_TRACKING.ui
  test "scope filters and every nested money resource remain isolated" do
    get studio_project_money_entries_path(@studio, @other)
    assert_response :not_found
    get studio_project_money_entry_path(@studio, @project, @private_entry)
    assert_response :not_found
    post settle_studio_project_money_entry_path(@studio, @project, @private_entry), params: { settlement: { amount: "1", occurred_on: Date.current, request_key: SecureRandom.uuid } }
    assert_response :not_found
    foreign_phase = @other.phases.create!(title: "Private phase")
    post studio_project_money_entries_path(@studio, @project), params: { money_entry: { title: "Wrong phase", committed_amount: "1", phase_id: foreign_phase.id } }
    assert_response :not_found
    get studio_project_money_entries_path(@studio, @project, phase_id: foreign_phase.id)
    assert_response :not_found
    %w[scope direction state].each do |field|
      get studio_project_money_entries_path(@studio, @project, field => "bogus")
      assert_response :unprocessable_entity
    end
    child = @studio.projects.create!(title: "Child", parent: @project)
    child.money_entries.create!(title: "Child cost", committed_amount: "10000", actor: users(:one), due_on: Date.current)
    get studio_project_money_entries_path(@studio, @project)
    assert_no_match(/Child cost/, response.body)
    get studio_project_money_entries_path(@studio, @project, scope: "contained", state: "due", direction: "cost")
    assert_includes response.body, "Child cost"
    assert_includes response.body, "Unfiltered scope totals"
    person = @studio.people.create!(name: "Guest", email_address: "guestmoney@example.test")
    engagement = @project.engagements.create!(person: person, role: "Guest", access_until: 1.day.from_now)
    guest = open_session
    guest.post guest_invitation_path, params: { token: engagement.issue! }
    guest.get studio_project_money_entries_path(@studio, @project)
    assert_equal 302, guest.response.status
    assert_not_includes guest.response.body, "Child cost"
  end

  # @covers MONEY_TRACKING.currency
  # @covers STUDIO_FOUNDATION.signup
  test "currency is editable before money and fixed afterwards" do
    patch studio_path(@studio), params: { studio: { currency: "GBP" } }
    assert_response :redirect
    post studio_project_money_entries_path(@studio, @project), params: { money_entry: { title: "Cost", committed_amount: "1" } }
    assert_response :redirect
    patch studio_path(@studio), params: { studio: { currency: "EUR" } }
    assert_response :unprocessable_entity
    assert_equal "GBP", @studio.reload.currency
  end
end
