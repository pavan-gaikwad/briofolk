require "test_helper"

# @covers PUBLIC_IDS.resolve
class PublicIdsTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:one)
    @studio = Studio.create!(name: "Public Studio")
    @studio.memberships.create!(user: @owner)
  end

  test "DUPLICATE_TITLES" do
    project = @studio.projects.create!(title: "Short film")
    first = project.tasks.create!(title: "Review")
    second = project.tasks.create!(title: "Review")
    assert_equal "review-#{first.public_id}", first.to_param
    assert_equal "review-#{second.public_id}", second.to_param
    assert_not_equal first.to_param, second.to_param
    assert_match(/\A[a-z][a-z0-9]{7}\z/, first.public_id)
    assert_not_equal first.id.to_s, first.public_id
  end

  test "EXHAUSTED_ID" do
    Template.install_starters!
    blank = Template.find_by!(key: "blank", studio_id: nil)
    sign_in_as @owner
    post "/studios/#{@studio.id}/projects", params: { template_id: blank.id, project: { title: "First reel" } }
    assert_response :redirect
    taken = @studio.projects.find_by!(title: "First reel").public_id
    Project.singleton_class.alias_method :__generate_public_id, :generate_public_id
    Project.define_singleton_method(:generate_public_id) { taken }
    assert_no_difference "Project.count" do
      post "/studios/#{@studio.id}/projects", params: { template_id: blank.id, project: { title: "Second reel" } }
    end
    assert_response :internal_server_error
    assert_nil @studio.projects.find_by(title: "Second reel")
  ensure
    if Project.respond_to?(:__generate_public_id)
      Project.singleton_class.alias_method :generate_public_id, :__generate_public_id
    end
  end

  test "LABELED_CANONICAL" do
    project = @studio.projects.create!(title: "Review the first cut")
    sign_in_as @owner
    get studio_project_path(@studio, project)
    assert_response :success
    assert_equal "/studios/#{@studio.to_param}/projects/#{project.to_param}", request.path
    assert_match(/\Areview-the-first-cut-[a-z][a-z0-9]{7}\z/, project.to_param)
    assert_includes response.body, "Review the first cut"
  end

  test "UNLABELED_CANONICAL" do
    invitation = @studio.invitations.new(email_address: "newcomer@example.test")
    assert invitation.issue, invitation.errors.full_messages.to_sentence
    assert_equal invitation.public_id, invitation.to_param
    sign_in_as @owner
    delete studio_invitation_path(@studio, invitation)
    assert_response :see_other
    assert invitation.reload.revoked_at
  end

  test "RENAME_REDIRECT_PUBLIC_ID_STABLE" do
    project = @studio.projects.create!(title: "Working title")
    previous = studio_project_path(@studio, project)
    public_id = project.public_id
    project.update!(title: "Finished title")
    assert_equal public_id, project.reload.public_id
    sign_in_as @owner
    get previous
    assert_response :found
    assert_match %r{/projects/finished-title-#{public_id}\z}, response.location
    follow_redirect!
    assert_response :success
  end

  test "NUMERIC_REDIRECT" do
    project = @studio.projects.create!(title: "Numbered reel")
    sign_in_as @owner
    get "/studios/#{@studio.id}/projects/#{project.id}?q=keep"
    assert_response :found
    follow_redirect!
    assert_response :found
    assert_match %r{/projects/#{project.to_param}\?q=keep\z}, response.location
  end

  test "BARE_REDIRECT" do
    project = @studio.projects.create!(title: "Bare reel")
    sign_in_as @owner
    get "/studios/#{@studio.to_param}/projects/#{project.public_id}"
    assert_response :found
    assert_match %r{/projects/#{project.to_param}\z}, response.location
  end

  test "CASE_REDIRECT" do
    project = @studio.projects.create!(title: "Cased reel")
    sign_in_as @owner
    get "/studios/#{@studio.to_param}/projects/cased-reel-#{project.public_id.upcase}"
    assert_response :found
    assert_match %r{/projects/#{project.to_param}\z}, response.location
  end

  test "POST_NUMERIC" do
    project = @studio.projects.create!(title: "Patch reel")
    sign_in_as @owner
    patch "/studios/#{@studio.id}/projects/#{project.id}", params: { project: { title: "Patched reel", lock_version: project.lock_version } }
    assert_equal "Patched reel", project.reload.title
    assert_not_equal request.fullpath, response.location
  end

  test "HIDDEN_NUMERIC" do
    project = private_project
    sign_in_as outsider
    get "/studios/#{@studio.to_param}/projects/#{project.id}"
    assert_hidden project.title
  end

  test "HIDDEN_PUBLIC_ID_AUTH_SCOPE_PUBLIC_ID_NOT_AUTH" do
    project = private_project
    sign_in_as outsider
    get "/studios/#{@studio.to_param}/projects/#{project.to_param}"
    assert_hidden project.title
  end

  test "WRONG_PARENT_CROSS_STUDIO_REJECTED" do
    project = @studio.projects.create!(title: "Home reel")
    other = @studio.projects.create!(title: "Other reel")
    task = project.tasks.create!(title: "Only here")
    sign_in_as @owner
    get "/studios/#{@studio.to_param}/projects/#{other.to_param}/tasks/#{task.to_param}"
    assert_hidden "Only here"
  end

  test "DERIVE_OWNERSHIP_forged_studio" do
    other = Studio.create!(name: "Elsewhere")
    other.memberships.create!(user: users(:two))
    project = other.projects.create!(title: "Foreign reel")
    sign_in_as @owner
    get "/studios/#{other.id}/projects/#{project.id}"
    assert_hidden "Foreign reel"
  end

  test "UNKNOWN_SEGMENT" do
    @studio.projects.create!(title: "Known reel")
    sign_in_as @owner
    get "/studios/#{@studio.to_param}/projects/missing1"
    assert_response :not_found
  end

  test "LABEL_ONLY" do
    @studio.projects.create!(title: "Known reel")
    sign_in_as @owner
    get "/studios/#{@studio.to_param}/projects/known-reel"
    assert_response :not_found
  end

  test "SIGNED_OUT" do
    project = @studio.projects.create!(title: "Signed out reel")
    get studio_project_path(@studio, project)
    assert_redirected_to new_session_path
  end

  test "ARTIFACT_MEMBER" do
    artifact = attached_file(@studio.projects.create!(title: "File reel"))
    sign_in_as @owner
    get artifact_path(artifact)
    assert_response :success
    assert_equal "note", response.body
  end

  test "ARTIFACT_GUEST" do
    project = @studio.projects.create!(title: "Guest reel")
    person = @studio.people.create!(name: "Guest", email_address: "guest-file@example.test")
    engagement = project.engagements.create!(person: person, role: "Reviewer", access_until: 1.day.from_now)
    engagement.accept!(engagement.issue!)
    artifact = engagement.artifacts.new
    artifact.file.attach(io: StringIO.new("note"), filename: "note.txt", content_type: "text/plain")
    artifact.save!
    sign_in_guest engagement
    get artifact_path(artifact)
    assert_response :success
    assert_equal "note", response.body
  end

  test "ARTIFACT_HIDDEN" do
    artifact = attached_file(@studio.projects.create!(title: "Hidden file"))
    get "/artifacts/#{artifact.id}"
    assert_response :not_found
    assert_not_includes response.body, "Hidden file"
  end

  test "ATOMIC_WRITES_failed_assignment_inserts_nothing" do
    existing = @studio.projects.create!(title: "Kept reel")
    Project.singleton_class.alias_method :__atomic_generate_public_id, :generate_public_id
    Project.define_singleton_method(:generate_public_id) { existing.public_id }
    assert_no_difference "Project.count" do
      assert_raises(PublicId::Exhausted) { @studio.projects.create!(title: "Dropped reel") }
    end
  ensure
    Project.singleton_class.alias_method :generate_public_id, :__atomic_generate_public_id if Project.respond_to?(:__atomic_generate_public_id)
  end

  test "SECRET_HANDLING_tokens_stay_digests" do
    invitation = @studio.invitations.new(email_address: "secret@example.test")
    token = invitation.issue
    assert token, invitation.errors.full_messages.to_sentence
    assert invitation.token_digest.present?
    assert_not_equal invitation.token_digest, invitation.public_id
    assert_not_includes invitation.to_param, invitation.token_digest
  end

  test "RETAIN_HISTORY_rename_keeps_the_record" do
    project = @studio.projects.create!(title: "History reel")
    assert_no_difference "Project.count" do
      project.update!(title: "History kept")
    end
    assert Project.exists?(project.id)
  end

  test "TEST_ISOLATION_uses_the_test_database" do
    assert_match(/test/, ActiveRecord::Base.connection_db_config.database.to_s)
  end

  test "ACCESSIBLE_UI_project_page_names_the_work" do
    project = @studio.projects.create!(title: "Readable reel")
    sign_in_as @owner
    get studio_project_path(@studio, project)
    assert_response :success
    assert_select "h1", text: "Readable reel"
  end

  private
    def outsider
      @outsider ||= User.create!(name: "Outside Member", email_address: "outside-public@example.test", password: "passwordpassword", password_confirmation: "passwordpassword").tap do |user|
        @studio.memberships.create!(user: user)
      end
    end

    def private_project
      @studio.projects.create!(title: "Quiet reel", visibility: "private", invited_member_ids: [ @owner.id ])
    end

    def assert_hidden(title)
      assert_response :not_found
      assert_not_includes response.body, title
    end

    def attached_file(project)
      artifact = project.artifacts.new
      artifact.file.attach(io: StringIO.new("note"), filename: "note.txt", content_type: "text/plain")
      artifact.save!
      artifact
    end

    def sign_in_guest(engagement)
      guest_session = engagement.guest_sessions.order(:id).last
      ActionDispatch::TestRequest.create.cookie_jar.tap do |jar|
        jar.signed[:guest_session_id] = guest_session.id
        cookies["guest_session_id"] = jar[:guest_session_id]
      end
    end
end
