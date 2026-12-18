require "test_helper"

class StudioFoundationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "Small Hours")
    @studio.memberships.create!(user: @user)
    @other = Studio.create!(name: "Elsewhere")
    @other.memberships.create!(user: users(:two))
  end

  # @covers STUDIO_FOUNDATION.signup
  test "signup creates the entire studio then supports return visits" do
    assert_difference [ "User.count", "Studio.count", "Membership.count", "Person.count" ], 1 do
      post registration_path, params: signup_params
    end
    assert_redirected_to studio_path(Studio.last)
    follow_redirect!
    assert_select "h1", "Night Jar"
    assert_select ".people-list", /Leela/
    delete session_path
    post session_path, params: { email_address: " LEELA@example.test ", password: "a long test password" }
    assert_redirected_to studio_path(Studio.last)
    follow_redirect!
    assert_select "h1", "Night Jar"
  end

  test "invalid signup has no partial records and preserves safe values" do
    [ signup_params.merge(studio_name: " "), signup_params.deep_merge(user: { password_confirmation: "wrong" }), signup_params.deep_merge(user: { password: "a" * 73 }), signup_params.deep_merge(user: { email_address: "ONE@example.com" }) ].each do |input|
      assert_no_difference [ "User.count", "Studio.count", "Membership.count", "Person.count" ] do
        post registration_path, params: input
        assert_response :unprocessable_entity
        assert_select "[role=alert]"
        assert_select "input[name='user[name]'][value='Leela']"
        assert_select "input[type=password][value]", count: 0
      end
    end
  end

  test "signed-in account can create another studio with a separate person" do
    sign_in_as @user
    assert_difference [ "Studio.count", "Membership.count", "Person.count" ], 1 do
      assert_no_difference("User.count") { post studios_path, params: { studio: { name: "Second Studio" } } }
    end
    assert_equal 2, @user.studios.count
    assert_equal 2, Person.where(user: @user).count
    get studios_path
    assert_select ".studio-card .card-link", count: 2
  end

  # @covers STUDIO_FOUNDATION.isolation
  test "private routes require login and all studio reads and writes are scoped" do
    get studio_path(@studio)
    assert_redirected_to new_session_path
    sign_in_as @user
    [ studio_path(@other), edit_studio_path(@other) ].each do |path|
      get path
      assert_response :not_found
      assert_not_includes response.body, "Elsewhere"
    end
    patch studio_path(@other), params: { studio: { name: "Stolen" } }
    assert_response :not_found
    assert_equal "Elsewhere", @other.reload.name
    post studio_invitations_path(@other), params: { invitation: { email_address: "guest@example.test" } }
    assert_response :not_found
    invitation = @other.invitations.new(email_address: "guest@example.test")
    invitation.issue
    delete studio_invitation_path(@studio, invitation)
    assert_response :not_found
    assert_nil invitation.reload.revoked_at
  end

  test "studio updates validate names and ignore ownership input" do
    sign_in_as @user
    patch studio_path(@studio), params: { studio: { name: " ", user_id: users(:two).id } }
    assert_response :unprocessable_entity
    assert_equal "Small Hours", @studio.reload.name
    patch studio_path(@studio), params: { studio: { name: "New Name", user_id: users(:two).id } }
    assert_redirected_to @studio.reload
    assert_equal [ @user.id ], @studio.user_ids
  end

  # @covers STUDIO_FOUNDATION.invites
  test "invitation signup is email bound and requires explicit acceptance" do
    invitation = @studio.invitations.new(email_address: "guest@example.test")
    token = invitation.issue
    get invitation_path(token: token)
    assert_response :success
    assert_select "a", "Create account to join"
    assert_no_difference "Studio.count" do
      post registration_path, params: signup_params.merge(token: token)
    end
    assert_equal "guest@example.test", User.last.email_address
    assert_no_difference("Membership.count") { get invitation_path(token: token) }
    assert_difference [ "Membership.count", "Person.count" ], 1 do
      patch invitation_path, params: { token: token }
    end
    assert_redirected_to @studio
    assert invitation.reload.accepted_at
    patch invitation_path, params: { token: token }
    assert_response :not_found
  end

  # @covers STUDIO_CLIENTS.people
  test "invitation acceptance reuses an existing studio directory person" do
    client = @studio.clients.create!(name: "Existing client")
    person = @studio.people.create!(name: "Existing person", email_address: users(:two).email_address, notes: "Keep history", client: client)
    invitation = @studio.invitations.new(email_address: users(:two).email_address)
    token = invitation.issue
    sign_in_as users(:two)
    assert_no_difference "Person.count" do
      patch invitation_path, params: { token: token }
    end
    person.reload
    assert_equal users(:two), person.user
    assert_equal client, person.client
    assert_equal "Keep history", person.notes
  end

  test "wrong identity expired revoked and renewed links grant no access" do
    invitation = @studio.invitations.new(email_address: users(:two).email_address)
    token = invitation.issue
    sign_in_as @user
    assert_no_difference "Membership.count" do
      patch invitation_path, params: { token: token }
      assert_response :forbidden
    end
    travel 8.days do
      get invitation_path(token: token)
      assert_response :not_found
    end
    sign_in_as users(:two)
    invitation.issue
    patch invitation_path, params: { token: token }
    assert_response :not_found
    fresh = invitation.issue
    invitation.update!(revoked_at: Time.current)
    patch invitation_path, params: { token: fresh }
    assert_response :not_found
    get invitation_path(token: "invalid")
    assert_response :not_found
  end

  test "core can issue renew and revoke but cannot invite existing members" do
    sign_in_as @user
    [ "invalid", @user.email_address ].each do |email|
      assert_no_difference "Invitation.count" do
        post studio_invitations_path(@studio), params: { invitation: { email_address: email } }
        assert_response :unprocessable_entity
      end
    end
    assert_emails 1 do
      post studio_invitations_path(@studio), params: { invitation: { email_address: "friend@example.test" } }
    end
    invitation = Invitation.last
    digest = invitation.token_digest
    assert_no_difference "Invitation.count" do
      post studio_invitations_path(@studio), params: { invitation: { email_address: "FRIEND@example.test" } }
    end
    assert_not_equal digest, invitation.reload.token_digest
    assert_not_includes ActionMailer::Base.deliveries.last.body.to_s, invitation.token_digest
    delete studio_invitation_path(@studio, invitation)
    assert invitation.reload.revoked_at
  end

  # @covers STUDIO_FOUNDATION.sessions
  test "authentication endpoints throttle attempts" do
    [ session_path, password_path, registration_path ].each do |path|
      11.times { post path, params: signup_params.deep_merge(user: { name: "" }).merge(email_address: "missing@example.test", password: "wrong") }
      assert_response :redirect
      assert_match /Try again/, flash[:alert]
    end
  end

  # @covers STUDIO_FOUNDATION.startup
  test "health and isolated test database" do
    get rails_health_check_path
    assert_response :success
    assert_equal "studioos_test", ActiveRecord::Base.connection_db_config.database
  end

  # @covers STUDIO_FOUNDATION.sessions
  # @covers STUDIO_FOUNDATION.shell
  test "single studio auto entry keeps the directory accessible" do
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studio_path(@studio)
    get root_path
    assert_redirected_to studio_path(@studio)
    get studios_path
    assert_response :success
    assert_select "h1", "Your studios"
    assert_select "[role=switch]", count: 0
    assert_select ".studio-card-footer", text: "Opens automatically on sign-in"
  end

  # @covers STUDIO_FOUNDATION.sessions
  # @covers STUDIO_FOUNDATION.shell
  test "defaults are exclusive explicit reversible and scoped to the current account" do
    second = Studio.create!(name: "Second studio")
    second.memberships.create!(user: @user)
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studios_path
    get root_path
    assert_redirected_to studios_path
    patch default_studio_path(@studio), params: { default: "true" }
    patch default_studio_path(second), params: { default: "1", return_to: "studio" }
    assert_redirected_to studio_path(second)
    assert_equal [ second.id ], @user.memberships.where(default_studio: true).pluck(:studio_id)
    assert_equal second, @user.default_studio
    get studios_path
    assert_response :success
    assert_select "[role=switch][aria-checked=true]", count: 1
    assert_select ".card-link [role=switch]", count: 0
    get studio_path(second)
    assert_select ".page-heading [role=switch][aria-checked=true]"
    delete session_path
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studio_path(second)
    get root_path
    assert_redirected_to studio_path(second)
    patch default_studio_path(@other), params: { default: "1" }
    assert_response :not_found
    assert_equal [ second.id ], @user.memberships.where(default_studio: true).pluck(:studio_id)
    assert_not @other.memberships.first.default_studio?
    patch default_studio_path(second), params: { default: "false" }
    assert_empty @user.memberships.where(default_studio: true)
    patch default_studio_path(second)
    assert @user.memberships.find_by!(studio: second).default_studio?
    patch default_studio_path(second), params: { default: "0" }
    assert_nil @user.default_studio
    delete session_path
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studios_path
    get root_path
    assert_redirected_to studios_path
  end

  # @covers STUDIO_FOUNDATION.sessions
  test "login deep links take priority over a default studio" do
    second = Studio.create!(name: "Second studio")
    second.memberships.create!(user: @user).set_default!(true)
    get studio_path(@studio)
    assert_redirected_to new_session_path
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studio_path(@studio)
  end

  # @covers STUDIO_FOUNDATION.sessions
  test "no studios land on the directory on login and root" do
    @user.memberships.destroy_all
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studios_path
    get root_path
    assert_redirected_to studios_path
  end

  # @covers STUDIO_FOUNDATION.sessions
  test "leaving a default studio falls back to the directory or sole remaining studio" do
    departing = @other.memberships.create!(user: @user)
    second = Studio.create!(name: "Second studio")
    second.memberships.create!(user: @user)
    departing.set_default!(true)
    sign_in_as @user
    delete studio_membership_path(@other, departing)
    assert_redirected_to studios_path
    assert_not Membership.exists?(departing.id)
    assert_nil @user.default_studio
    delete session_path
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studios_path
    departing = @other.memberships.create!(user: @user)
    departing.set_default!(true)
    second.memberships.find_by!(user: @user).destroy!
    delete studio_membership_path(@other, departing)
    assert_not Membership.exists?(departing.id)
    delete session_path
    post session_path, params: { email_address: @user.email_address, password: "password" }
    assert_redirected_to studio_path(@studio)
    get root_path
    assert_redirected_to studio_path(@studio)
  end

  # @covers STUDIO_FOUNDATION.sessions
  test "switching defaults reloads stale memberships and rolls back failed changes" do
    first = @user.memberships.first
    second = Studio.create!(name: "Second studio").memberships.create!(user: @user)
    first.set_default!(true)
    second.set_default!(true)
    first.set_default!(true)
    assert_equal [ first.id ], @user.memberships.where(default_studio: true).pluck(:id)
    second.update_column(:display_name, "x" * 101)
    assert_raises(ActiveRecord::RecordInvalid) { second.set_default!(true) }
    assert_equal [ first.id ], @user.memberships.where(default_studio: true).pluck(:id)
    second.update_column(:display_name, "Second")
    second.set_default!(false)
    assert first.reload.default_studio?
  end

  # @covers STUDIO_FOUNDATION.sessions
  test "database rejects multiple defaults even when model operations are bypassed" do
    @user.memberships.first.set_default!(true)
    second = Studio.create!(name: "Second studio").memberships.create!(user: @user)
    assert_raises ActiveRecord::RecordNotUnique do
      Membership.transaction(requires_new: true) { second.update_columns(default_studio: true) }
    end
    assert_equal [ @studio.id ], @user.memberships.where(default_studio: true).pluck(:studio_id)
  end

  private
    def signup_params
      { studio_name: "Night Jar", user: { name: "Leela", email_address: "leela@example.test", password: "a long test password", password_confirmation: "a long test password" } }
    end
end
