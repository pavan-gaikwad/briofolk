require "test_helper"

class StudioFeedbackTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "Music studio")
    @member = @studio.memberships.create!(user: @user)
    @a = @studio.projects.create!(title: "Song A", budget_amount: "50000")
    @b = @studio.projects.create!(title: "Song B", parent: @a)
    @c = @studio.projects.create!(title: "Song C", parent: @a)
    @foreign = Studio.create!(name: "Elsewhere").projects.create!(title: "Private")
    sign_in_as @user
  end

  test "one agreement allocates costs and payments across projects without duplicate totals" do
    post studio_project_engagements_path(@studio, @a), params: {
      name: "Bass player", email_address: "bass@example.test",
      engagement: { role: "Three bass tracks", kind: "collaborator", currency: "USD", agreed_amount: "18000", access_until: 1.month.from_now.iso8601 },
      engagement_scope: { mode: "custom", project_ids: [ @b.id, @c.id ], amounts: { @a.id => "8000", @b.id => "5000", @c.id => "5000" } }
    }
    assert_response :redirect, response.body[/<div class="form-errors".*?<\/div>/m]
    agreement = @studio.engagements.last
    assert_equal [ @a.id, @b.id, @c.id ].sort, agreement.project_ids.sort
    assert_equal 1, MoneyEntry.where(engagement: agreement).count
    entry = agreement.money_entry
    entry.settle!({ amount: "6000.01", occurred_on: @studio.today, request_key: SecureRandom.uuid }, actor: @user)
    assert_equal 6000.01.to_d, agreement.paid_allocations(entry.paid).values.sum
    [ @a, @b, @c ].each do |project|
      get studio_project_engagements_path(@studio, project)
      assert_select "a", text: "Three bass tracks"
      get studio_project_money_entries_path(@studio, project)
      assert_response :success
      assert_select ".money-table th", text: /Allocated to this scope/
    end
    direct = MoneyOverview.new(MoneyEntry.for_projects([ @a.id ]), project_ids: [ @a.id ]).totals
    assert_equal 8000, direct[:committed]
    combined = MoneyOverview.new(MoneyEntry.for_projects([ @a.id, @b.id, @c.id ]), project_ids: [ @a.id, @b.id, @c.id ]).totals
    assert_equal 18000, combined[:committed]
    assert_equal 6000.01.to_d, combined[:paid]
    get studio_project_money_entries_path(@studio, @a, scope: "contained")
    assert_response :success
    assert_select ".money-table tbody tr", count: 1
    shared = @b.deliverables.create!(title: "Bass B")
    private_work = @foreign.deliverables.create!(title: "Secret")
    patch share_studio_project_engagement_path(@studio, @a, agreement), params: { deliverable_ids: [ shared.id ] }
    assert_response :redirect
    guest = open_session
    token = agreement.issue!
    guest.post guest_invitation_path, params: { token: token }
    guest.get guest_room_path
    assert_equal 200, guest.response.status
    assert_includes guest.response.body, "Bass B"
    assert_not_includes guest.response.body, "Secret"
    guest.post submit_guest_room_path, params: { deliverable_id: shared.id, body: "Bass take", links: "https://example.test/bass.wav" }
    assert_equal 302, guest.response.status
    assert_equal "submitted", shared.reload.status
    guest.post submit_guest_room_path, params: { deliverable_id: private_work.id, links: "https://example.test/private.wav" }
    assert_equal 404, guest.response.status
    patch share_studio_project_engagement_path(@studio, @a, agreement), params: { deliverable_ids: [ private_work.id ] }
    assert_response :not_found
    patch studio_project_engagement_path(@studio, @a, agreement), params: { engagement: { role: "Three bass tracks", lock_version: agreement.reload.lock_version }, engagement_scope: { mode: "equal", project_ids: [ @foreign.id ] } }
    assert_response :not_found
    assert_equal 3, agreement.reload.projects.count
    patch studio_project_engagement_path(@studio, @a, agreement), params: { engagement: { role: "Three bass tracks", lock_version: agreement.lock_version }, engagement_scope: { mode: "equal", project_ids: [] } }
    assert_response :unprocessable_entity
    assert_equal 3, agreement.reload.projects.count
    patch studio_project_engagement_path(@studio, @a, agreement), params: { engagement: { role: "Three bass tracks", lock_version: agreement.lock_version }, engagement_scope: { mode: "unallocated", project_ids: [ @b.id, @c.id ] } }
    assert_response :redirect
    assert_equal 0, MoneyOverview.new(MoneyEntry.for_projects([ @a.id ]), project_ids: [ @a.id ]).totals[:committed]
    assert_equal 18000, MoneyOverview.new([ entry.reload ]).totals[:committed]
    get studio_project_money_entries_path(@studio, @a)
    assert_select ".scope-explanation", text: /awaiting allocation/
  end

  test "equal allocation conserves cents and custom changes validate totals" do
    person = @studio.people.create!(name: "Player", email_address: "player@example.test")
    agreement = @a.engagements.new(person: person, role: "Tracks", agreed_amount: "10", access_until: 1.month.from_now, currency: "USD", money_actor: @user, studio: @studio)
    agreement.configure_projects(ids: [ @b.id, @c.id ], mode: "equal")
    agreement.save!
    assert_equal [ 3.34.to_d, 3.33.to_d, 3.33.to_d ], agreement.cost_allocations.values
    [ "0", "0.01", "0.02", "1", "9.99", "10" ].each do |paid|
      assert_equal paid.to_d, agreement.paid_allocations(paid.to_d).values.sum
    end
    agreement.configure_projects(ids: [ @b.id, @c.id ], mode: "custom", amounts: { @a.id.to_s => "1", @b.id.to_s => "2", @c.id.to_s => "3" })
    assert_not agreement.save
    assert_equal "equal", agreement.reload.allocation_mode
    patch studio_project_engagement_path(@studio, @a, agreement), params: { engagement: { role: "Stale edit", lock_version: agreement.lock_version - 1 } }
    assert_response :conflict
    assert_equal "Tracks", agreement.reload.role
  end

  test "budget is explicit and validates precision without replacing planned costs" do
    @a.money_entries.create!(title: "Plan", planned_amount: "1000", direction: "cost", actor: @user)
    get studio_project_money_entries_path(@studio, @a)
    assert_select ".project-budget-card", text: /50,000.00/
    patch studio_project_path(@studio, @a), params: { project: { budget_amount: "0", lock_version: @a.reload.lock_version } }
    assert_response :redirect
    assert_equal 0, @a.reload.budget_amount
    assert_not @studio.update(currency: "EUR")
    @studio.reload
    patch studio_project_path(@studio, @a), params: { project: { budget_amount: "12.345", lock_version: @a.lock_version } }
    assert_response :unprocessable_entity
    assert_equal 0, @a.reload.budget_amount
    patch studio_project_path(@studio, @a), params: { project: { budget_amount: "", lock_version: @a.lock_version } }
    assert_response :redirect
    assert_nil @a.reload.budget_amount
  end

  test "studio creation accepts a separate address and rolls back invalid identities" do
    assert_difference "Studio.count", 1 do
      post studios_path, params: { studio: { name: "App studio", currency: "INR", time_zone: "UTC" }, studio_email: "me@app.example" }
    end
    assert_response :redirect
    studio = @user.studios.find_by!(name: "App studio")
    assert_equal "me@app.example", studio.memberships.find_by!(user: @user).email_identity.address
    assert_no_difference "Studio.count" do
      post studios_path, params: { studio: { name: "Invalid email", currency: "INR", time_zone: "UTC" }, studio_email: "not an email" }
    end
    assert_response :unprocessable_entity
    delete session_path
    assert_difference "Studio.count", 1 do
      post registration_path, params: { user: { name: "New maker", email_address: "maker@example.test", password: "password-for-testing", password_confirmation: "password-for-testing" }, studio_name: "First studio", studio_email: "maker@work.example" }
    end
    assert_response :redirect
    user = User.find_by!(email_address: "maker@example.test")
    assert_equal "maker@work.example", user.memberships.first.email_identity.address
    assert_nil user.memberships.first.email_identity.verified_at
  end

  test "studio identities require verification and never change account email" do
    account_email = @user.email_address
    patch studio_identity_path(@studio, kind: "personal"), params: { identity: { display_name: "Stage name", address: "pavan@music.example" } }
    assert_response :redirect
    identity = @member.reload.email_identity
    assert_nil identity.verified_at
    assert_equal account_email, @member.notification_email
    token = URI.decode_www_form(URI.parse(ActionMailer::Base.deliveries.last.body.decoded[/http\S+/]).query).to_h.fetch("token")
    get studio_identity_path(@studio, kind: "personal", token: token)
    assert_response :success
    assert_nil identity.reload.verified_at
    patch studio_confirm_identity_path(@studio, kind: "personal"), params: { token: "wrong" }
    assert_response :not_found
    patch studio_confirm_identity_path(@studio, kind: "personal"), params: { token: token }
    assert_response :redirect
    assert_equal "pavan@music.example", @member.reload.notification_email
    assert_equal "Stage name", @user.name_in(@studio)
    assert_equal account_email, @user.reload.email_address
    patch studio_confirm_identity_path(@studio, kind: "personal"), params: { token: token }
    assert_response :not_found
    patch studio_identity_path(@studio, kind: "studio"), params: { identity: { address: "hello@music.example" } }
    assert_nil @studio.reload.reply_address
    contact = @studio.email_identity
    expired = contact.issue!(address: contact.address, user: @user)
    contact.update!(expires_at: 1.second.ago)
    assert_raises(ActiveRecord::RecordNotFound) { contact.verify!(expired, user: @user) }
    fresh = contact.issue!(address: contact.address, user: @user)
    contact.verify!(fresh, user: @user)
    invitation = @studio.invitations.create!(email_address: "guest@example.test", token_digest: "test", expires_at: 1.day.from_now)
    email = InvitationMailer.invite(invitation, "test")
    assert_equal [ "hello@music.example" ], email.reply_to
    assert_includes email[:from].to_s, "Music studio via Briofolk"
    patch studio_identity_path(@studio, kind: "personal"), params: { identity: { address: "" } }
    assert_response :redirect
    assert_equal account_email, @member.reload.notification_email
  end
end
