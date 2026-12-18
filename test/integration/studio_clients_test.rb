require "test_helper"

# @covers STUDIO_CLIENTS.registry
class StudioClientsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "Small Hours")
    @studio.memberships.create!(user: @user)
    @other = Studio.create!(name: "Elsewhere")
    @other.memberships.create!(user: users(:two))
  end

  test "REGISTRY_SUCCESS" do
    sign_in_as @user
    assert_difference "@studio.clients.count", 1 do
      post studio_clients_path(@studio), params: { client: { kind: "company", name: "  Starbucks  ", notes: "Launch partner" } }
    end
    client = @studio.clients.last
    assert_equal "Starbucks", client.name
    assert_redirected_to studio_client_path(@studio, client)
    get studio_clients_path(@studio)
    assert_select "a", "Starbucks"
  end

  test "CLIENT_EDIT_SUCCESS" do
    client = client!(name: "Starbucks", notes: "Old")
    sign_in_as @user
    patch studio_client_path(@studio, client), params: { client: { name: "Starbucks Coffee", notes: "New" } }
    assert_redirected_to studio_client_path(@studio, client.reload)
    assert_equal [ "Starbucks Coffee", "New" ], client.reload.values_at(:name, :notes)
  end

  test "CLIENT_ARCHIVE_SUCCESS" do
    client = client!
    sign_in_as @user
    patch archive_studio_client_path(@studio, client)
    assert client.reload.archived?
    get studio_clients_path(@studio)
    assert_select "a", text: client.name, count: 0
  end

  test "CLIENT_RESTORE_SUCCESS" do
    client = client!(archived_at: Time.current)
    sign_in_as @user
    patch restore_studio_client_path(@studio, client)
    assert_not client.reload.archived?
    assert_redirected_to studio_client_path(@studio, client)
  end

  test "CLIENT_ARCHIVED_OPEN_SUCCESS" do
    client = client!(archived_at: Time.current)
    sign_in_as @user
    get studio_client_path(@studio, client)
    assert_response :success
    assert_select "h1", client.name
    assert_select "p", "Archived client"
  end

  test "CLIENT_DEFAULT_LIST_SUCCESS" do
    archived = client!(name: "Starbucks", archived_at: Time.current)
    active = client!(name: "Nike")
    sign_in_as @user
    get studio_clients_path(@studio)
    assert_select "a", active.name
    assert_select "a", text: archived.name, count: 0
  end

  test "CLIENT_ARCHIVED_FILTER_SUCCESS" do
    archived = client!(name: "Starbucks", archived_at: Time.current)
    active = client!(name: "Nike")
    sign_in_as @user
    get studio_clients_path(@studio, filter: "archived")
    assert_select "a", archived.name
    assert_select "a", text: active.name, count: 0
  end

  test "CLIENT_UNAUTHENTICATED_SCENARIO" do
    client = client!
    [ studio_clients_path(@studio), studio_client_path(@studio, client), new_studio_client_path(@studio), edit_studio_client_path(@studio, client) ].each do |path|
      get path
      assert_redirected_to new_session_path
    end
    assert_no_difference "Client.count" do
      post studio_clients_path(@studio), params: { client: { name: "Hidden" } }
    end
  end

  test "CLIENT_UNAUTHORIZED_SCENARIO" do
    client = client!
    sign_in_as users(:two)
    get studio_clients_path(@studio)
    assert_response :not_found
    assert_no_difference "Client.count" do
      post studio_clients_path(@studio), params: { client: { name: "Stolen" } }
    end
    assert_response :not_found
    patch archive_studio_client_path(@studio, client)
    assert_response :not_found
    assert_not client.reload.archived?
  end

  test "CLIENT_INVALID_SCENARIO" do
    client!(name: "Apple")
    assert_invalid_client(name: " apple ")
  end

  test "CLIENT_INVALID_BLANK_SCENARIO" do
    assert_invalid_client(name: "")
  end

  test "CLIENT_INVALID_WHITESPACE_SCENARIO" do
    assert_invalid_client(name: "   ")
  end

  test "CLIENT_INVALID_OVERSIZED_SCENARIO" do
    assert_invalid_client(name: "a" * 101)
  end

  test "CLIENT_INVALID_NOTES_SCENARIO" do
    assert_invalid_client(name: "Starbucks", notes: "n" * 4001)
  end

  test "CLIENT_INVALID_ARCHIVED_NAME_SCENARIO" do
    client!(name: "Starbucks", archived_at: Time.current)
    assert_invalid_client(name: "STARBUCKS")
  end

  test "CLIENT_FOREIGN_SCENARIO" do
    foreign = @other.clients.create!(name: "Apple", notes: "Secret")
    sign_in_as @user
    get studio_client_path(@studio, foreign)
    assert_response :not_found
    assert_not_includes response.body, "Secret"
  end

  test "CLIENT_NOT_FOUND_SCENARIO" do
    sign_in_as @user
    get studio_client_path(@studio, 0)
    assert_response :not_found
    assert_not_includes response.body, "Starbucks"
  end

  test "CLIENT_DESTROY_FORBIDDEN_SCENARIO" do
    client = client!
    sign_in_as @user
    assert_no_difference "Client.count" do
      delete studio_client_path(@studio, client)
    end
    assert_response :not_found
    assert client.reload
  end

  test "invariant_AUTH_SCOPE" do
    foreign = @other.clients.create!(name: "Private", notes: "Do not disclose")
    sign_in_as @user
    get studio_client_path(@studio, foreign)
    assert_response :not_found
    assert_not_includes response.body, foreign.notes
  end

  test "invariant_DERIVE_OWNERSHIP" do
    sign_in_as @user
    post studio_clients_path(@studio), params: { client: { kind: "company", name: "Derived", studio_id: @other.id } }
    assert_equal @studio, Client.order(:created_at).last.studio
  end

  # @covers STUDIO_CLIENTS.people
  test "PEOPLE_SUCCESS" do
    sign_in_as @user
    assert_difference "@studio.people.count", 1 do
      post studio_people_path(@studio), params: { person: { name: "Leena", email_address: " LEENA@example.test " } }
    end
    assert_equal "leena@example.test", @studio.people.last.email_address
  end

  test "PERSON_CORE_CONTACT_SUCCESS" do
    person = @studio.people.find_by!(user: @user)
    client = client!()
    sign_in_as @user
    patch studio_person_path(@studio, person), params: { person: { name: person.name, client_id: client.id } }
    assert_equal client, person.reload.client
  end

  test "PERSON_OMITTED_CLIENT_SUCCESS" do
    person = person!(client: client!())
    sign_in_as @user
    patch studio_person_path(@studio, person), params: { person: { name: "Maya Updated", notes: "Kept" } }
    assert_equal "Starbucks", person.reload.client.name
  end

  test "PERSON_EMPTY_CLIENT_SUCCESS" do
    person = person!(client: client!())
    sign_in_as @user
    patch studio_person_path(@studio, person), params: { person: { name: person.name, client_id: "" } }
    assert_nil person.reload.client
  end

  test "PERSON_ARCHIVED_CLIENT_SUCCESS" do
    client = client!(archived_at: Time.current)
    person = person!()
    sign_in_as @user
    patch studio_person_path(@studio, person), params: { person: { name: person.name, client_id: client.id } }
    assert_equal client, person.reload.client
  end

  test "PERSON_ENGAGEMENT_EMAIL_SUCCESS" do
    person = person!(notes: "Keep")
    project = @studio.projects.create!(title: "Film")
    sign_in_as @user
    assert_no_difference "Person.count" do
      post studio_project_engagements_path(@studio, project), params: engagement_params(email_address: " MAYA@example.test ", name: "Replacement")
    end
    assert_equal person, Engagement.last.person
    assert_equal [ "Maya", "Keep" ], person.reload.values_at(:name, :notes)
  end

  # @covers STUDIO_CLIENTS.individual
  test "INDIVIDUAL_SUCCESS" do
    sign_in_as @user
    assert_difference [ "Client.count", "Person.count" ], 1 do
      post studio_clients_path(@studio), params: { client: { kind: "individual", name: "Priya Shah", email_address: "priya@example.test", person_notes: "Preferred contact", notes: "ignored" } }
    end
    client = @studio.clients.last
    assert_equal "", client.notes.to_s
    assert_equal [ client, "Preferred contact" ], [ @studio.people.last.client, @studio.people.last.notes ]
  end

  test "ORGANIZATION_SUCCESS" do
    sign_in_as @user
    assert_difference("Client.count", 1) do
      assert_no_difference("Person.count") { post studio_clients_path(@studio), params: { client: { kind: "company", name: "Apple", notes: "Partner" } } }
    end
    assert_equal "Partner", @studio.clients.last.notes
  end

  test "INDIVIDUAL_IGNORED_NOTES_SUCCESS" do
    sign_in_as @user
    post studio_clients_path(@studio), params: { client: { kind: "individual", name: "Priya", email_address: "priya@example.test", notes: "n" * 5000 } }
    assert_response :redirect
    assert_nil @studio.clients.last.notes
  end

  test "ORGANIZATION_IGNORED_EMAIL_SUCCESS" do
    sign_in_as @user
    assert_no_difference("Person.count") { post studio_clients_path(@studio), params: { client: { kind: "company", name: "Apple", email_address: "bad", phone: "p" * 50, person_notes: "n" * 5000 } } }
    assert_response :redirect
  end

  test "ORGANIZATION_TAKEN_EMAIL_SUCCESS" do
    person!()
    sign_in_as @user
    assert_no_difference("Person.count") { post studio_clients_path(@studio), params: { client: { kind: "company", name: "Apple", email_address: "maya@example.test" } } }
    assert_response :redirect
  end

  test "INDIVIDUAL_IGNORED_OVERSIZED_CLIENT_NOTES_SUCCESS" do
    sign_in_as @user
    post studio_clients_path(@studio), params: { client: { kind: "individual", name: "Priya", email_address: "priya@example.test", notes: "n" * 5000 } }
    assert_response :redirect
  end

  test "ORGANIZATION_IGNORED_PERSON_FIELDS_SUCCESS" do
    sign_in_as @user
    post studio_clients_path(@studio), params: { client: { kind: "company", name: "Apple", email_address: "bad", phone: "p" * 100, person_notes: "n" * 5000 } }
    assert_response :redirect
  end

  # @covers STUDIO_CLIENTS.affiliation
  test "AFFILIATION_SUCCESS" do
    person, client = person!(), client!()
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { person_id: person.id, client_id: client.id }
    assert_equal client, person.reload.client
  end

  test "CONTACT_CLEARED_SUCCESS" do
    person = person!(client: client!())
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { person_id: person.id, client_id: "" }
    assert_nil person.reload.client
  end

  test "CONTACT_EXISTING_EMAIL_SUCCESS" do
    person, client = person!(), client!()
    sign_in_as @user
    assert_no_difference("Person.count") { patch affiliation_studio_people_path(@studio), params: { email: " MAYA@example.test ", client_id: client.id } }
    assert_equal client, person.reload.client
  end

  test "CONTACT_MOVED_SUCCESS" do
    old_client = client!(name: "Old")
    new_client = client!(name: "New")
    person = person!(client: old_client)
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { person_id: person.id, client_id: new_client.id }
    assert_equal new_client, person.reload.client
  end

  test "CONTACT_ON_ARCHIVED_SUCCESS" do
    client = client!(archived_at: Time.current)
    person = person!()
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { person_id: person.id, client_id: client.id }
    assert_equal client, person.reload.client
  end

  test "PERSON_EMAIL_OMITTED_SUCCESS" do
    person = person!()
    sign_in_as @user
    patch studio_person_path(@studio, person), params: { person: { name: "New Maya" } }
    assert_equal "maya@example.test", person.reload.email_address
  end

  test "PERSON_EMAIL_NORMALIZED_SUCCESS" do
    person = person!()
    sign_in_as @user
    patch studio_person_path(@studio, person), params: { person: { name: "New Maya", email_address: " MAYA@EXAMPLE.TEST " } }
    assert_response :redirect
    assert_equal "maya@example.test", person.reload.email_address
  end

  test "PERSON_NEW_ADDRESS_SEPARATE_SUCCESS" do
    old = person!()
    sign_in_as @user
    post studio_people_path(@studio), params: { person: { name: "New Maya", email_address: "new-maya@example.test" } }
    assert_not_equal old.id, @studio.people.last.id
  end

  test "PERSON_STUDIO_EMAIL_REUSE_SUCCESS" do
    member = @studio.memberships.find_by!(user: @user)
    member.activate_email!("studio@example.test")
    sign_in_as @user
    assert_no_difference("Person.count") { patch affiliation_studio_people_path(@studio), params: { email: "STUDIO@example.test", client_id: client!.id } }
    assert_response :redirect
  end

  test "PERSON_LOGIN_NOT_ALIAS_SUCCESS" do
    member = @studio.memberships.find_by!(user: @user)
    member.activate_email!("studio@example.test")
    sign_in_as @user
    assert_difference("Person.count", 1) { post studio_people_path(@studio), params: { person: { name: "Login contact", email_address: @user.email_address } } }
  end

  test "PERSON_EMAIL_OTHER_STUDIO_SUCCESS" do
    person!()
    assert @other.people.create!(name: "Other Maya", email_address: "maya@example.test")
  end

  test "PERSON_STUDIO_EMAIL_FALLBACK_SUCCESS" do
    member = @studio.memberships.find_by!(user: @user)
    assert_equal @user.email_address, member.person.email_address
  end

  test "PERSON_STUDIO_EMAIL_CONFIRMED_SUCCESS" do
    member = @studio.memberships.find_by!(user: @user)
    identity = member.create_email_identity!(address: "studio@example.test", requested_by: @user)
    token = identity.issue!(address: identity.address, user: @user)
    sign_in_as @user
    patch studio_confirm_identity_path(@studio, kind: "personal"), params: { token: token }
    assert_equal "studio@example.test", member.person.reload.email_address
    assert_equal @user.email_address, @user.reload.email_address
  end

  test "PERSON_STUDIO_EMAIL_PENDING_SUCCESS" do
    member = @studio.memberships.find_by!(user: @user)
    old = member.person.email_address
    member.create_email_identity!(address: "pending@example.test", requested_by: @user).issue!(address: "pending@example.test", user: @user)
    assert_equal old, member.person.reload.email_address
  end

  test "PERSON_STUDIO_EMAIL_CLEAR_SUCCESS" do
    member = @studio.memberships.find_by!(user: @user)
    member.activate_email!("studio@example.test")
    member.create_email_identity!(address: "studio@example.test", requested_by: @user, verified_at: Time.current)
    sign_in_as @user
    patch studio_identity_path(@studio, kind: "personal"), params: { identity: { address: "", display_name: member.name } }
    assert_equal @user.email_address, member.person.reload.email_address
  end

  test "CONTACT_STUDIO_EMAIL_SUCCESS" do
    member = @studio.memberships.find_by!(user: @user)
    member.activate_email!("studio@example.test")
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { email: "studio@example.test", client_id: client!.id }
    assert_response :redirect
  end

  test "PERSON_REJOIN_STUDIO_IDENTITY_SUCCESS" do
    membership = @studio.memberships.find_by!(user: @user)
    person = membership.person
    membership.activate_email!("retained@example.test")
    @studio.remove_member!(actor: @user, membership_id: membership.id) rescue membership.destroy!
    @studio.memberships.create!(user: @user)
    assert_equal [ person.id, "retained@example.test" ], [ @studio.people.find_by!(user: @user).id, person.reload.email_address ]
  end

  %w[PERSON_UNAUTHENTICATED_SCENARIO INDIVIDUAL_UNAUTHENTICATED_SCENARIO AFFILIATION_UNAUTHENTICATED_SCENARIO].each do |scenario|
    test scenario do
      case scenario
      when "PERSON_UNAUTHENTICATED_SCENARIO"
        get studio_people_path(@studio)
      when "INDIVIDUAL_UNAUTHENTICATED_SCENARIO"
        post studio_clients_path(@studio), params: { client: { kind: "individual", name: "No", email_address: "no@example.test" } }
      when "AFFILIATION_UNAUTHENTICATED_SCENARIO"
        patch affiliation_studio_people_path(@studio), params: { person_id: @studio.people.first.id, client_id: "" }
      end
      assert_redirected_to new_session_path
    end
  end

  %w[PERSON_UNAUTHORIZED_SCENARIO INDIVIDUAL_UNAUTHORIZED_SCENARIO AFFILIATION_UNAUTHORIZED_SCENARIO].each do |scenario|
    test scenario do
      sign_in_as users(:two)
      case scenario
      when "PERSON_UNAUTHORIZED_SCENARIO"
        post studio_people_path(@studio), params: { person: { name: "No", email_address: "no@example.test" } }
      when "INDIVIDUAL_UNAUTHORIZED_SCENARIO"
        post studio_clients_path(@studio), params: { client: { kind: "individual", name: "No", email_address: "no@example.test" } }
      when "AFFILIATION_UNAUTHORIZED_SCENARIO"
        patch affiliation_studio_people_path(@studio), params: { person_id: @studio.people.first.id, client_id: "" }
      end
      assert_response :not_found
    end
  end

  {
    "PERSON_INVALID_SCENARIO" => { name: "Maya", email_address: "" },
    "PERSON_INVALID_NAME_SCENARIO" => { name: " ", email_address: "maya@example.test" },
    "PERSON_INVALID_NOTES_SCENARIO" => { name: "Maya", email_address: "maya@example.test", notes: "n" * 4001 },
    "PERSON_INVALID_PHONE_SCENARIO" => { name: "Maya", email_address: "maya@example.test", phone: "p" * 41 },
    "PERSON_INVALID_EMAIL_FORMAT_SCENARIO" => { name: "Maya", email_address: "not-an-email" }
  }.each do |scenario, input|
    test scenario do
      sign_in_as @user
      assert_no_difference("Person.count") { post studio_people_path(@studio), params: { person: input } }
      assert_response :unprocessable_entity
    end
  end

  test "PERSON_EMAIL_TAKEN_SCENARIO" do
    person!()
    sign_in_as @user
    assert_no_difference("Person.count") { post studio_people_path(@studio), params: { person: { name: "Duplicate", email_address: "MAYA@example.test" } } }
    assert_response :unprocessable_entity
  end

  %w[PERSON_EMAIL_TAKEN_UPDATE_SCENARIO PERSON_IDENTITY_LOCKED_SCENARIO].each do |scenario|
    test scenario do
      person = person!()
      original_client = person.client
      sign_in_as @user
      patch studio_person_path(@studio, person), params: { person: { name: "Changed", email_address: "different@example.test", client_id: client!.id } }
      assert_response :unprocessable_entity
      assert_includes response.body, "Email cannot be changed here"
      person.reload
      assert_equal [ "Maya", "maya@example.test", original_client ], [ person.name, person.email_address, person.client ]
    end
  end

  test "PERSON_GUEST_EMAIL_LOCKED_SCENARIO" do
    person = person!()
    project = project!()
    engagement = project.engagements.create!(person: person, role: "Guest", access_until: 1.day.from_now)
    engagement.accept!(engagement.issue!)
    GuestReturnLink.issue_for(engagement)
    return_link = engagement.guest_return_links.last
    sign_in_as @user
    message = engagement.conversation.messages.create!(user: @user, body: "Queued update")
    notification = Notification.find_by!(source: message, engagement: engagement)
    original = [ engagement.id, engagement.guest_session_ids, return_link.id, notification.email_address ]
    patch studio_person_path(@studio, person), params: { person: { name: "Changed", email_address: "different@example.test", client_id: client!.id } }
    assert_response :unprocessable_entity
    assert_equal "maya@example.test", person.reload.email_address
    assert_equal original, [ engagement.reload.id, engagement.guest_session_ids, GuestReturnLink.find(return_link.id).id, notification.reload.email_address ]
  end

  test "PERSON_FOREIGN_CLIENT_SCENARIO" do
    sign_in_as @user
    post studio_people_path(@studio), params: { person: { name: "Maya", email_address: "maya@example.test", client_id: @other.clients.create!(name: "Foreign").id } }
    assert_response :not_found
  end

  test "PERSON_CLIENT_NOT_FOUND_SCENARIO" do
    sign_in_as @user
    post studio_people_path(@studio), params: { person: { name: "Maya", email_address: "maya@example.test", client_id: 0 } }
    assert_response :not_found
  end

  test "PERSON_NOT_FOUND_SCENARIO" do
    sign_in_as @user
    get studio_person_path(@studio, 0)
    assert_response :not_found
  end

  test "PERSON_DESTROY_FORBIDDEN_SCENARIO" do
    person = person!()
    sign_in_as @user
    assert_no_difference("Person.count") { delete studio_person_path(@studio, person) }
    assert_response :not_found
  end

  {
    "INDIVIDUAL_INVALID_SCENARIO" => { kind: "individual", name: "Priya", email_address: "" },
    "INDIVIDUAL_INVALID_KIND_SCENARIO" => { kind: "vendor", name: "Priya", email_address: "p@example.test" },
    "INDIVIDUAL_INVALID_PHONE_SCENARIO" => { kind: "individual", name: "Priya", email_address: "p@example.test", phone: "p" * 41 },
    "INDIVIDUAL_INVALID_EMAIL_LENGTH_SCENARIO" => { kind: "individual", name: "Priya", email_address: "a" * 250 + "@x.test" },
    "INDIVIDUAL_INVALID_NOTES_SCENARIO" => { kind: "individual", name: "Priya", email_address: "p@example.test", person_notes: "n" * 4001 },
    "ORGANIZATION_INVALID_NOTES_SCENARIO" => { kind: "company", name: "Apple", notes: "n" * 4001 }
  }.each do |scenario, input|
    test scenario do
      sign_in_as @user
      assert_no_difference [ "Client.count", "Person.count" ] do
        post studio_clients_path(@studio), params: { client: input }
      end
      assert_response :unprocessable_entity
      if scenario == "INDIVIDUAL_INVALID_KIND_SCENARIO"
        assert_no_difference [ "Client.count", "Person.count" ] do
          post studio_clients_path(@studio), params: { client: { name: "Missing kind" } }
        end
        assert_response :unprocessable_entity
      end
    end
  end

  test "INDIVIDUAL_INVALID_NAME_SCENARIO" do
    client!(name: "Apple")
    sign_in_as @user
    post studio_clients_path(@studio), params: { client: { kind: "individual", name: "apple", email_address: "new@example.test" } }
    assert_response :unprocessable_entity
  end

  %w[INDIVIDUAL_EMAIL_TAKEN_SCENARIO INDIVIDUAL_CORE_EMAIL_TAKEN_SCENARIO].each do |scenario|
    test scenario do
      email = scenario.include?("CORE") ? @studio.people.find_by!(user: @user).email_address : person!().email_address
      sign_in_as @user
      assert_no_difference [ "Client.count", "Person.count" ] do
        post studio_clients_path(@studio), params: { client: { kind: "individual", name: "Priya", email_address: email } }
      end
      assert_response :unprocessable_entity
      assert_includes response.body, "This email is already on a person"
    end
  end

  test "INDIVIDUAL_PARTIAL_SCENARIO" do
    sign_in_as @user
    original = Client.method(:transaction)
    Client.define_singleton_method(:transaction) do |**options, &block|
      ActiveRecord::Base.transaction(**options) { block.call; raise ActiveRecord::RecordNotUnique }
    end
    assert_no_difference [ "Client.count", "Person.count" ] do
      post studio_clients_path(@studio), params: { client: { kind: "individual", name: "Priya", email_address: "priya@example.test" } }
    end
    assert_response :conflict
  ensure
    Client.define_singleton_method(:transaction, original) if original
  end

  test "AFFILIATION_FOREIGN_SCENARIO" do
    person = person!()
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { person_id: person.id, client_id: @other.clients.create!(name: "Foreign").id }
    assert_response :not_found
    assert_nil person.reload.client
  end

  %w[AFFILIATION_NOT_FOUND_SCENARIO AFFILIATION_UNKNOWN_EMAIL_SCENARIO].each do |scenario|
    test scenario do
      sign_in_as @user
      params = scenario.include?("EMAIL") ? { email: "missing@example.test", client_id: client!.id } : { person_id: 0, client_id: client!.id }
      patch affiliation_studio_people_path(@studio), params: params
      assert_response :not_found
    end
  end

  %w[AFFILIATION_INVALID_SCENARIO AFFILIATION_INVALID_BOTH_SCENARIO].each do |scenario|
    test scenario do
      sign_in_as @user
      input = scenario.include?("BOTH") ? { person_id: person!.id, email: "maya@example.test" } : {}
      patch affiliation_studio_people_path(@studio), params: input
      assert_response :unprocessable_entity
    end
  end

  test "AFFILIATION_INVALID_EMAIL_SCENARIO" do
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { email: "bad", client_id: client!.id }
    assert_response :unprocessable_entity
    assert_includes response.body, "Email address is invalid"
  end

  test "PERSON_STUDIO_EMAIL_TAKEN_SCENARIO" do
    person!()
    sign_in_as @user
    post studio_people_path(@studio), params: { person: { name: "Other", email_address: "MAYA@example.test" } }
    assert_response :unprocessable_entity
  end

  test "PERSON_STUDIO_EMAIL_CONFLICT_SCENARIO" do
    taken = person!()
    member = @studio.memberships.find_by!(user: @user)
    identity = member.create_email_identity!(address: taken.email_address, requested_by: @user)
    token = identity.issue!(address: taken.email_address, user: @user)
    old = member.person.email_address
    sign_in_as @user
    patch studio_confirm_identity_path(@studio, kind: "personal"), params: { token: token }
    assert_equal "This email is already used in this studio.", flash[:alert]
    assert_equal old, member.person.reload.email_address
    assert_nil identity.reload.verified_at
  end

  test "PERSON_STUDIO_EMAIL_FALLBACK_CONFLICT_SCENARIO" do
    member = @studio.memberships.find_by!(user: @user)
    original = member.person
    member.activate_email!("studio@example.test")
    @studio.people.create!(name: "Login holder", email_address: @user.email_address)
    member.create_email_identity!(address: "studio@example.test", requested_by: @user, verified_at: Time.current)
    sign_in_as @user
    patch studio_identity_path(@studio, kind: "personal"), params: { identity: { address: "", display_name: member.name } }
    assert_equal "This email is already used in this studio.", flash[:alert]
    assert_equal "studio@example.test", original.reload.email_address
  end

  test "CONTACT_LOGIN_NOT_ALIAS_SCENARIO" do
    member = @studio.memberships.find_by!(user: @user)
    member.activate_email!("studio@example.test")
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { email: @user.email_address, client_id: client!.id }
    assert_response :not_found
  end

  test "invariant_ATOMIC_WRITES" do
    sign_in_as @user
    assert_no_difference [ "Client.count", "Person.count" ] do
      post studio_clients_path(@studio), params: { client: { kind: "individual", name: "Priya", email_address: "bad" } }
    end
  end

  test "invariant_RETAIN_HISTORY" do
    person = person!()
    project = @studio.projects.create!(title: "History")
    engagement = project.engagements.create!(person: person, role: "Guest", access_until: 1.day.from_now)
    sign_in_as @user
    patch affiliation_studio_people_path(@studio), params: { person_id: person.id, client_id: client!.id }
    assert_equal engagement, Engagement.find(engagement.id)
  end

  test "constraint_ATOMIC_INDIVIDUAL" do
    sign_in_as @user
    assert_no_difference [ "Client.count", "Person.count" ] do
      post studio_clients_path(@studio), params: { client: { kind: "individual", name: "Priya", email_address: "bad" } }
    end
  end

  test "constraint_NO_DESTROY" do
    person = person!()
    sign_in_as @user
    delete studio_person_path(@studio, person)
    assert Person.exists?(person.id)
  end

  test "constraint_EMAIL_UNIQUE" do
    person!()
    duplicate = @studio.people.new(name: "Duplicate", email_address: "MAYA@example.test")
    assert_not duplicate.valid?
    assert @other.people.create!(name: "Allowed", email_address: "maya@example.test")
  end

  # @covers STUDIO_CLIENTS.project
  test "PROJECT_CLIENT_SUCCESS" do
    project, client = project!(), client!()
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: client.id } }
    assert_equal client, project.reload.client
    follow_redirect!
    assert_includes response.body, "Client #{client.name}"
  end

  test "PROJECT_CREATE_WITH_CLIENT_SUCCESS" do
    client = client!()
    sign_in_as @user
    post studio_projects_path(@studio), params: project_create_params("Client film", client_id: client.id)
    assert_response :redirect
    assert_equal client, @studio.projects.find_by!(title: "Client film").client
  end

  test "PROJECT_CLIENT_CHANGED_SUCCESS" do
    old_client, new_client = client!(name: "Old"), client!(name: "New")
    project = project!(client: old_client)
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: new_client.id } }
    assert_equal new_client, project.reload.client
  end

  test "PROJECT_CLIENT_CLEARED_SUCCESS" do
    project = project!(client: client!())
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: "" } }
    assert_nil project.reload.client
  end

  test "PROJECT_WITHOUT_CLIENT_SUCCESS" do
    sign_in_as @user
    assert_no_difference("Client.count") { post studio_projects_path(@studio), params: project_create_params("Audience work") }
    assert_nil @studio.projects.find_by!(title: "Audience work").client
  end

  test "PROJECT_CLIENT_KEEPS_ARCHIVED_SUCCESS" do
    client = client!()
    project = project!(client: client)
    client.archive!
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { title: "Renamed" } }
    assert_equal client, project.reload.client
  end

  test "PROJECT_CLIENT_NO_MONEY_SUCCESS" do
    project, client = project!(), client!()
    before = [ Engagement.count, DeliverableShare.count, ActionMailer::Base.deliveries.size, MoneyEntry.count ]
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: client.id } }
    assert_equal before, [ Engagement.count, DeliverableShare.count, ActionMailer::Base.deliveries.size, MoneyEntry.count ]
  end

  test "PROJECT_TEMPLATE_CHILDREN_SUCCESS" do
    Template.install_starters!
    album = Template.find_by!(key: "album", studio_id: nil)
    client = client!()
    sign_in_as @user
    post studio_projects_path(@studio), params: { template_id: album.id, project: { title: "EP", client_id: client.id }, phase_names: "Direction" }
    parent = @studio.projects.find_by!(title: "EP")
    assert_equal client, parent.client
    assert parent.children.any?
    assert parent.children.all? { |child| child.client.nil? }
  end

  test "PROJECT_CLIENT_MOVE_SUCCESS" do
    client = client!()
    parent = project!(title: "Parent", client: client)
    child = project!(title: "Child")
    sign_in_as @user
    patch studio_project_path(@studio, child), params: { project: { parent_id: parent.id } }
    assert_nil child.reload.client
    patch studio_project_path(@studio, parent), params: { project: { parent_id: child.id } }
    assert_equal client, parent.reload.client
  end

  test "PROJECT_TEMPLATE_CAPTURE_SUCCESS" do
    client = client!()
    project = project!(client: client)
    template = Template.capture(project)
    assert_not_includes template.structure.keys, "client_id"
    assert_not_includes template.structure.keys, "contacts"
  end

  test "PROJECT_CLIENT_UNAUTHENTICATED_SCENARIO" do
    project = project!()
    patch studio_project_path(@studio, project), params: { project: { client_id: client!.id } }
    assert_redirected_to new_session_path
  end

  test "PROJECT_CLIENT_FOREIGN_SCENARIO" do
    project = project!()
    foreign = @other.clients.create!(name: "Foreign")
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: foreign.id } }
    assert_response :not_found
    assert_nil project.reload.client
  end

  test "PROJECT_CLIENT_UNAUTHORIZED_SCENARIO" do
    project = project!()
    sign_in_as users(:two)
    patch studio_project_path(@studio, project), params: { project: { client_id: @other.clients.create!(name: "Other").id } }
    assert_response :not_found
  end

  test "PROJECT_CLIENT_FORM_INVALID_SCENARIO" do
    project, client = project!(), client!()
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { title: "", client_id: client.id } }
    assert_response :unprocessable_entity
    assert_select "option[value='#{client.id}'][selected]"
    assert_nil project.reload.client
  end

  test "PROJECT_CLIENT_NOT_FOUND_SCENARIO" do
    sign_in_as @user
    patch studio_project_path(@studio, 0), params: { project: { client_id: client!.id } }
    assert_response :not_found
  end

  test "PROJECT_CLIENT_UNKNOWN_SCENARIO" do
    project = project!()
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: 0 } }
    assert_response :not_found
  end

  test "PROJECT_CLIENT_ARCHIVED_SCENARIO" do
    project = project!()
    archived = client!(archived_at: Time.current)
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: archived.id } }
    assert_response :unprocessable_entity
    assert_nil project.reload.client
  end

  test "PROJECT_CREATE_ARCHIVED_SCENARIO" do
    archived = client!(archived_at: Time.current)
    sign_in_as @user
    assert_no_difference("Project.count") { post studio_projects_path(@studio), params: project_create_params("No", client_id: archived.id) }
    assert_response :unprocessable_entity
  end

  test "PROJECT_TEMPLATE_CLIENT_INVALID_SCENARIO" do
    Template.install_starters!
    album = Template.find_by!(key: "album", studio_id: nil)
    archived = client!(archived_at: Time.current)
    sign_in_as @user
    assert_no_difference("Project.count") do
      post studio_projects_path(@studio), params: { template_id: album.id, project: { title: "No tree", client_id: archived.id }, phase_names: "Direction" }
    end
    assert_response :unprocessable_entity
  end

  test "invariant_CROSS_STUDIO_REJECTED" do
    project = project!()
    sign_in_as @user
    patch studio_project_path(@studio, project), params: { project: { client_id: @other.clients.create!(name: "Foreign").id } }
    assert_response :not_found
    assert_nil project.reload.client
  end

  test "constraint_STUDIO_SCOPE" do
    project = project!()
    project.client = @other.clients.create!(name: "Foreign")
    assert_not project.valid?
  end

  test "constraint_CLIENT_OPTIONAL" do
    project = project!()
    assert_nil project.client
    assert @studio.clients.empty?
  end

  test "constraint_SHARED_SURFACES" do
    project, client = project!(), client!()
    counts = [ Engagement.count, MoneyEntry.count, GuestReturnLink.count, Notification.count ]
    project.update!(client: client)
    assert_equal counts, [ Engagement.count, MoneyEntry.count, GuestReturnLink.count, Notification.count ]
  end

  test "constraint_TEMPLATE_CLIENT_BOUNDARY" do
    parent = project!(client: client!())
    child = project!(title: "Child", parent: parent)
    assert_nil child.client
    assert_not_includes Template.capture(parent).structure.keys, "client_id"
  end

  # @covers STUDIO_CLIENTS.privacy
  test "PRIVACY_SUCCESS" do
    client = client!(notes: "Core client secret")
    person = person!(client: client, phone: "555-secret", notes: "Core person secret")
    project = project!(client: client)
    engagement = project.engagements.create!(person: person, role: "Review", kind: "client", access_until: 1.day.from_now)
    sign_in_guest(engagement)
    get guest_room_path
    assert_response :success
    assert_includes response.body, client.name
    assert_includes response.body, person.email_address
    %w[Core\ client\ secret Core\ person\ secret 555-secret].each { |secret| assert_not_includes response.body, secret.delete("\\") }
  end

  %w[CLIENT_NAME_VISIBLE_SUCCESS CLIENT_NAME_VISIBLE_COLLABORATOR_SUCCESS CLIENT_NAME_VISIBLE_ARCHIVED_SUCCESS].each do |scenario|
    test scenario do
      client = client!()
      project = project!(client: client)
      client.archive! if scenario.include?("ARCHIVED")
      person = person!()
      kind = scenario.include?("COLLABORATOR") ? "collaborator" : "client"
      engagement = project.engagements.create!(person: person, role: "Guest", kind: kind, access_until: 1.day.from_now)
      sign_in_guest(engagement)
      get guest_room_path
      assert_includes response.body, "Client #{client.name}"
      assert_includes response.body, engagement.kind_label
    end
  end

  test "CLIENT_NAME_UNSET_SUCCESS" do
    project = project!()
    engagement = project.engagements.create!(person: person!(), role: "Guest", access_until: 1.day.from_now)
    sign_in_guest(engagement)
    get guest_room_path
    assert_not_includes response.body, "Client Starbucks"
  end

  test "NOTES_UNAUTHENTICATED_SCENARIO" do
    get studio_clients_path(@studio)
    assert_redirected_to new_session_path
    get studio_people_path(@studio)
    assert_redirected_to new_session_path
  end

  test "NOTES_GUEST_FORBIDDEN_SCENARIO" do
    engagement = project!().engagements.create!(person: person!(), role: "Guest", access_until: 1.day.from_now)
    sign_in_guest(engagement)
    get studio_clients_path(@studio)
    assert_response :not_found
    get studio_people_path(@studio)
    assert_response :not_found
  end

  test "NOTES_LEAK_FORBIDDEN_SCENARIO" do
    client = client!(notes: "Client secret")
    person = person!(client: client, phone: "555-secret", notes: "Person secret")
    project = project!(client: client)
    engagement = project.engagements.create!(person: person, role: "Review", kind: "client", access_until: 1.day.from_now)
    body = GuestMailer.invitation(engagement, engagement.issue!).body.to_s
    assert_includes body, client.name
    %w[Client\ secret Person\ secret 555-secret].each { |secret| assert_not_includes body, secret.delete("\\") }
  end

  test "NOTES_LEAK_RETURN_MAIL_SCENARIO" do
    client = client!(notes: "Client secret")
    person = person!(client: client, notes: "Person secret")
    engagement = project!(client: client).engagements.create!(person: person, role: "Review", kind: "client", access_until: 1.day.from_now)
    body = GuestMailer.return_access(person.email_address, [ [ engagement, "safe-token" ] ]).body.to_s
    engagement.accept!(engagement.issue!)
    sign_in_as @user
    message = engagement.conversation.messages.create!(user: @user, body: "Safe update")
    attention_body = NotificationMailer.attention(Notification.find_by!(source: message, engagement: engagement)).body.to_s
    [ body, attention_body ].each do |mail_body|
      assert_includes mail_body, "Reviewer"
      assert_includes mail_body, client.name
      assert_not_includes mail_body, "Client secret"
      assert_not_includes mail_body, "Person secret"
    end
  end

  test "CONTACT_NOT_ACCESS_SCENARIO" do
    person!(client: client!())
    get guest_room_path
    assert_response :not_found
  end

  # @covers STUDIO_CLIENTS.ui
  test "UI_SUCCESS" do
    sign_in_as @user
    get studio_clients_path(@studio)
    assert_select "h1", "Clients"
    get studio_people_path(@studio)
    assert_select "h1", "People"
  end

  test "UI_EMPTY_CLIENTS_SUCCESS" do
    sign_in_as @user
    get studio_clients_path(@studio)
    assert_includes response.body, "you can skip this"
    assert_includes response.body, "brand, label, or commissioner"
  end

  test "UI_REVIEWER_LABEL_SUCCESS" do
    project = project!()
    sign_in_as @user
    get new_studio_project_engagement_path(@studio, project)
    assert_includes response.body, "Reviewer — reviews work"
    assert_not_includes response.body, "Client — reviews work"
  end

  test "UI_INVITE_NON_CONTACT_SUCCESS" do
    project = project!(client: client!())
    outsider = person!(name: "A outsider")
    contact = person!(name: "Z contact", email_address: "contact@example.test", client: project.client)
    sign_in_as @user
    get new_studio_project_engagement_path(@studio, project)
    assert_select "option[value='#{outsider.id}']"
    assert_select "#person_id option:nth-child(2)", value: contact.id.to_s
  end

  test "UI_INVITE_WITHOUT_CLIENT_SUCCESS" do
    project = project!()
    person = person!()
    sign_in_as @user
    get new_studio_project_engagement_path(@studio, project)
    assert_select "option[value='#{person.id}']"
  end

  test "UI_NO_CUSTOMER_COPY_SUCCESS" do
    sign_in_as @user
    [ studio_clients_path(@studio), studio_people_path(@studio), studio_path(@studio) ].each do |path|
      get path
      refute_match(/customer/i, response.body)
    end
  end

  test "UI_NO_REPRESENTATIVE_SUCCESS" do
    Template.install_starters!
    sign_in_as @user
    get new_studio_project_path(@studio, template_id: blank_template.id)
    assert_select "[name*='representative'], [name*='main_contact']", count: 0
  end

  test "UI_SEARCH_ISOLATED_SUCCESS" do
    client!(name: "Local Match")
    @other.clients.create!(name: "Foreign Match")
    sign_in_as @user
    get studio_clients_path(@studio, q: "Match")
    assert_includes response.body, "Local Match"
    assert_not_includes response.body, "Foreign Match"
  end

  test "UI_SEARCH_PEOPLE_EMAIL_SUCCESS" do
    person!()
    sign_in_as @user
    get studio_people_path(@studio, q: "MAYA@EXAMPLE")
    assert_includes response.body, "maya@example.test"
  end

  test "UI_CORE_NAV_SUCCESS" do
    sign_in_as @user
    get studio_path(@studio)
    assert_select "nav[aria-label='Studio directories'] a", text: "Clients"
    assert_select "nav[aria-label='Studio directories'] a", text: "People"
  end

  test "UI_GUEST_NO_DIRECTORY_NAV_SUCCESS" do
    engagement = project!().engagements.create!(person: person!(), role: "Guest", access_until: 1.day.from_now)
    sign_in_guest(engagement)
    get guest_room_path
    assert_select "nav[aria-label='Studio directories']", count: 0
  end

  test "UI_REVIEWER_GUEST_LABEL_SUCCESS" do
    engagement = project!().engagements.create!(person: person!(), role: "Review", kind: "client", access_until: 1.day.from_now)
    sign_in_guest(engagement)
    get guest_room_path
    assert_includes response.body, "Reviewer — reviews work"
    assert_equal "client", engagement.kind
  end

  test "UI_REVIEWER_CONVERSATIONS_SUCCESS" do
    project = project!()
    engagement = project.engagements.create!(person: person!(), role: "Review", kind: "client", access_until: 1.day.from_now)
    sign_in_as @user
    get studio_project_conversations_path(@studio, project)
    assert_select ".work-list small", text: engagement.person.name
  end

  test "UI_REVIEWER_NOW_SUCCESS" do
    project = project!()
    deliverable = project.deliverables.create!(title: "Cut", status: "submitted")
    engagement = project.engagements.create!(person: person!(), role: "Review", kind: "client", access_until: 1.day.from_now)
    engagement.deliverables << deliverable
    sign_in_as @user
    reasons = StudioNow.new(@studio).groups[:reviews].flat_map { |row| row[:reasons] }
    assert_includes reasons, "Awaiting review · Shared with reviewers: #{engagement.person.name}"
  end

  test "DIRECTORY_QUERY_INVALID_SCENARIO" do
    sign_in_as @user
    get studio_clients_path(@studio, q: "q" * 201)
    assert_response :unprocessable_entity
    get studio_people_path(@studio, q: "q" * 201)
    assert_response :unprocessable_entity
  end

  test "DIRECTORY_UNAUTHENTICATED_SCENARIO" do
    get studio_clients_path(@studio)
    assert_redirected_to new_session_path
  end

  test "DIRECTORY_GUEST_FORBIDDEN_SCENARIO" do
    engagement = project!().engagements.create!(person: person!(), role: "Guest", access_until: 1.day.from_now)
    sign_in_guest(engagement)
    get studio_people_path(@studio)
    assert_response :not_found
  end

  test "UI_STUDIO_EMAIL_SEARCH_SUCCESS" do
    membership = @studio.memberships.find_by!(user: @user)
    membership.activate_email!("studio-search@example.test")
    membership.update!(display_name: "Current Studio Name")
    sign_in_as @user
    get studio_people_path(@studio, q: "Current Studio Name")
    assert_select ".people-list a", text: "Current Studio Name"
    get new_studio_project_engagement_path(@studio, project!)
    assert_select "select[name=person_id] option", text: "Current Studio Name"
    get studio_people_path(@studio, q: "studio-search")
    assert_select ".people-list a", text: membership.person.studio_name
    get studio_people_path(@studio, q: @user.email_address)
    assert_select ".people-list a", text: membership.person.studio_name, count: 0
  end

  test "invariant_SECRET_HANDLING" do
    engagement = project!().engagements.create!(person: person!(), role: "Guest", access_until: 1.day.from_now)
    token = engagement.issue!
    body = GuestMailer.invitation(engagement, token).body.to_s
    assert_not_includes body, engagement.token_digest
  end

  test "constraint_MEMBERSHIP_NOT_ACCESS" do
    person!(client: client!())
    get guest_room_path
    assert_response :not_found
  end

  test "constraint_CORE_NOTES" do
    client = client!(notes: "Core secret")
    engagement = project!(client: client).engagements.create!(person: person!(), role: "Guest", access_until: 1.day.from_now)
    sign_in_guest(engagement)
    get guest_room_path
    assert_not_includes response.body, "Core secret"
  end

  test "constraint_NO_PROJECT_ROSTER" do
    Template.install_starters!
    sign_in_as @user
    get new_studio_project_path(@studio, template_id: blank_template.id)
    assert_select "[name*='representative'], [name*='main_contact']", count: 0
  end

  test "constraint_REVIEWER_LABEL" do
    engagement = project!().engagements.create!(person: person!(), role: "Review", kind: "client", access_until: 1.day.from_now)
    assert_equal "Reviewer", engagement.kind_label
    assert_equal "client", engagement.kind
    assert_includes GuestMailer.invitation(engagement, engagement.issue!).body.to_s, "Reviewer — reviews work"
  end

  test "constraint_CUSTOMER_HIDDEN" do
    sign_in_as @user
    get studio_clients_path(@studio)
    refute_match(/customer/i, response.body)
  end

  private
    def sign_in_guest(engagement)
      engagement.accept!(engagement.issue!) unless engagement.accepted_at
      guest_session = engagement.guest_sessions.order(:id).last
      ActionDispatch::TestRequest.create.cookie_jar.tap do |jar|
        jar.signed[:guest_session_id] = guest_session.id
        cookies["guest_session_id"] = jar[:guest_session_id]
      end
    end

    def blank_template
      Template.install_starters!
      Template.find_by!(key: "blank", studio_id: nil)
    end

    def project_create_params(title, client_id: nil)
      { template_id: blank_template.id, phase_names: "", project: { title: title, client_id: client_id } }
    end

    def project!(**attributes)
      @studio.projects.create!({ title: "Film" }.merge(attributes))
    end

    def person!(**attributes)
      @studio.people.create!({ name: "Maya", email_address: "maya@example.test" }.merge(attributes))
    end

    def engagement_params(email_address:, name:)
      { email_address: email_address, name: name, engagement: { role: "Reviewer", kind: "client", access_until: 1.month.from_now.iso8601 } }
    end

    def client!(**attributes)
      @studio.clients.create!({ name: "Starbucks" }.merge(attributes))
    end

    def assert_invalid_client(**attributes)
      sign_in_as @user
      assert_no_difference "Client.count" do
        post studio_clients_path(@studio), params: { client: { kind: "company" }.merge(attributes) }
      end
      assert_response :unprocessable_entity
      assert_select "[role=alert]"
    end
end
