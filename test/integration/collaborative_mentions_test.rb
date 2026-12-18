require "test_helper"

# @covers COLLABORATIVE_MENTIONS.compose
# @covers COLLABORATIVE_MENTIONS.identity
# @covers COLLABORATIVE_MENTIONS.audience
# @covers COLLABORATIVE_MENTIONS.inbox
class CollaborativeMentionsTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Mentions")
    @studio.memberships.create!(user: users(:one))
    @studio.memberships.create!(user: users(:two))
    @project = @studio.projects.create!(title: "Film")
    @task = @project.tasks.create!(title: "Cut")
    @person = @studio.people.find_by!(user: users(:two))
    @self = @studio.people.find_by!(user: users(:one))
    sign_in_as users(:one)
  end

  def reference(person = @person, start: 0)
    text = "@#{person.studio_name}"
    { "field" => "body", "start" => start, "end" => start + text.encode("UTF-16LE").bytesize / 2, "text" => text, "person_id" => person.id }
  end

  def comment(body = "#{reference['text']} please review", refs = [ reference ])
    @task.comments.create!(project: @project, user: users(:one), body: body, mention_references: refs)
  end

  # @covers COLLABORATIVE_MENTIONS.assignment
  test "tasks_positive final title order overrides manual assignment and deduplicates alerts" do
    first = reference.merge("field" => "title")
    second = reference(@self, start: first["end"] + 5).merge("field" => "title")
    title = "#{first['text']} and #{second['text']}"
    post studio_project_work_items_path(@studio, @project, kind: "tasks"), params: {
      work_item: { title: title, assignee_id: @self.id, description: reference["text"],
        mention_references: [ second, reference.merge("field" => "description"), first ].to_json } }
    assert_response :redirect
    task = @project.tasks.order(:id).last
    assert_equal @person.id, task.assignee_id
    assert_equal 3, task.mention_occurrences.count
    assert_equal 1, Notification.where(source: task, user: users(:two)).count
    notice = Notification.find_by!(source: task, user: users(:two))
    assert notice.mention?
    assert_equal studio_project_task_path(@studio, @project, task), notice.destination
    task.update!(assignee: @self, plan_actor: users(:one))
    task.update!(title: title + " later", mention_references: task.mention_references)
    assert_equal @self.id, task.reload.assignee_id
    patch studio_project_task_path(@studio, @project, task), params: { task: {
      description: "Updated #{reference['text']}", mention_references: [
        first, second, reference(start: 8).merge("field" => "description") ].to_json,
      lock_version: task.lock_version } }
    assert_response :see_other
    assert_equal 3, task.reload.mention_occurrences.count
  end

  test "tasks_positive removed first and no title mentions use remaining or manual assignment" do
    ref = reference.merge("field" => "title")
    task = @project.tasks.create!(title: "  #{ref['text']}  ", mention_references: [ ref.merge("start" => 2, "end" => ref["end"] + 2) ])
    assert_equal @person.id, task.assignee_id
    assert_equal 0, task.mention_occurrences.sole.start
    [ nil, @self ].each do |manual|
      plain = @project.tasks.create!(title: "Plain title", description: ref["text"],
        assignee: manual, mention_references: [ ref.merge("field" => "description") ])
      manual ? assert_equal(manual.id, plain.assignee_id) : assert_nil(plain.assignee_id)
    end
    task.update!(title: "No mentions", mention_references: [])
    assert_equal @person.id, task.reload.assignee_id
    assert_empty task.mention_occurrences
    ordinary = @project.tasks.create!(title: "Ordinary", assignee: @person)
    assert_not Notification.find_by!(source: ordinary).mention?
  end

  test "tasks_negative unassignable title recipient and invalid ranges never write" do
    ref = reference.merge("field" => "title")
    people = @project.assignable_people.where(id: @self.id)
    @project.define_singleton_method(:assignable_people) { people }
    assert_no_difference [ "Task.count", "Mention.count", "Notification.count" ] do
      task = @project.tasks.new(title: ref["text"], mention_references: [ ref ])
      assert_not task.save
      assert_includes task.errors.full_messages.join, "MENTION_UNASSIGNABLE"
    end
    assert_no_difference [ "Task.count", "Mention.count", "Notification.count" ] do
      post studio_project_work_items_path(@studio, @project, kind: "tasks"), params: {
        work_item: { title: ref["text"], mention_references: [ ref.merge("end" => 999) ].to_json } }
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /MENTION_INVALID/
      assert_select "input[name='work_item[mention_references]']"
    end
  end

  test "tasks_negative forbidden recipients invalid descriptions and notification failures roll back" do
    outsider = Studio.create!(name: "Other").people.create!(name: "Outsider", email_address: "outsider@example.test")
    refs = [ reference.merge("field" => "title") ]
    assert_no_difference [ "Task.count", "Mention.count", "Notification.count" ] do
      task = @project.tasks.new(title: reference(outsider)["text"], mention_references: [ reference(outsider).merge("field" => "title") ])
      assert_not task.save
      assert_includes task.errors.full_messages.join, "MENTION_FORBIDDEN"
      task = @project.tasks.new(title: reference["text"], description: "x" * 10001, assignee: @self, mention_references: refs)
      assert_not task.save
      assert_equal @self.id, task.assignee_id
    end
    failure = ->(record) { raise ActiveRecord::RecordInvalid, record }
    Notification.set_callback(:create, :before, failure)
    begin
      assert_no_difference [ "Task.count", "Mention.count", "Notification.count" ] do
        assert_raises(ActiveRecord::RecordInvalid) { @project.tasks.create!(title: reference["text"], mention_references: refs) }
      end
    ensure
      Notification.skip_callback(:create, :before, failure)
    end
  end

  test "comments_positive task file decision and task panel save actionable occurrences" do
    file = @project.artifacts.create!(url: "https://example.com/draft")
    decision = @project.decisions.create!(statement: "Ship it", user: users(:one))
    paths = [ studio_project_comments_path(@studio, @project, task_id: @task),
      studio_project_comments_path(@studio, @project, artifact_id: file),
      comment_studio_project_decision_path(@studio, @project, decision),
      comment_studio_project_task_path(@studio, @project, @task) ]
    paths.each do |path|
      assert_difference [ "Comment.count", "Mention.count", "Notification.mentions.count" ], 1 do
        post path, params: { comment: { body: "#{reference['text']} please review", mention_references: [ reference ].to_json } }
        assert_response :see_other
      end
      saved = Comment.last
      notice = Notification.find_by!(source: saved)
      assert_includes notice.destination, "#comment-#{saved.id}"
      get notice.destination
      assert_response :success
      assert_select "#comment-#{saved.id} mark[data-person-id='#{@person.id}']", reference["text"]
    end
    sign_in_as users(:two)
    get mentions_studio_notifications_path(@studio)
    assert_select ".mention-excerpt", count: 4, text: /please review/
    notice = Notification.last
    patch studio_notification_path(@studio, notice)
    assert_redirected_to notice.destination
  end

  test "comments_positive picker scope excluded text duplicate names and renamed identities" do
    @studio.memberships.find_by!(user: users(:two)).update!(display_name: @self.studio_name)
    @person.update!(email_address: "visible@example.test")
    get studio_project_comments_path(@studio, @project, task_id: @task)
    assert_select "button[data-person-id='#{@person.id}']", text: /visible@example.test/
    assert_select "button[data-person-id='all']", count: 0
    assert_not_includes response.body, users(:two).email_address
    saved = comment
    original = saved.mention_references
    @studio.memberships.find_by!(user: users(:two)).update!(display_name: "Renamed")
    saved.update!(body: "#{saved.body} again", mention_references: original)
    assert_equal @person.id, saved.mention_occurrences.sole.person_id
    assert_equal original.sole["text"], saved.mention_occurrences.sole.text
    assert_no_difference "Notification.count" do
      comment("email@example.com @all @Renamed", [])
    end
  end

  test "comments_positive repeated occurrences unicode trimming removal quiet edits and new recipients" do
    text = reference["text"]
    body = "  🎬 #{text} and #{text}  "
    refs = [ reference(start: 5), reference(start: 5 + text.encode("UTF-16LE").bytesize / 2 + 5) ]
    saved = comment(body, refs)
    assert_equal 2, saved.mention_occurrences.count
    assert_equal 3, saved.mention_occurrences.order(:start).first.start
    assert_equal 1, Notification.where(source: saved).count
    refs = saved.mention_references
    assert_no_difference "Notification.count" do
      saved.update!(body: saved.body + " later", mention_references: refs)
      saved.update!(body: "#{text} only", mention_references: [ reference ])
    end
    assert_equal 1, saved.mention_occurrences.count
    assert_difference "Notification.count", 1 do
      saved.update!(body: "#{text} #{reference(@self)['text']}", mention_references: [ reference, reference(@self, start: text.length + 1) ])
    end
    saved.update!(body: "No tags", mention_references: [])
    assert_empty saved.mention_occurrences
    assert_difference("Notification.count", 1) { saved.update!(body: text, mention_references: [ reference ]) }
  end

  test "comments_positive private audience and revoked inbox email and source deletion" do
    private_project = @studio.projects.create!(title: "Private", visibility: "private", plan_actor: users(:one))
    private_task = private_project.tasks.create!(title: "Secret")
    get studio_project_comments_path(@studio, private_project, task_id: private_task)
    assert_select "button[data-person-id='#{@person.id}']", count: 0
    private_project.project_memberships.create!(user: users(:two))
    saved = private_task.comments.create!(project: private_project, user: users(:one), body: reference["text"], mention_references: [ reference ])
    notice = Notification.find_by!(source: saved)
    assert notice.accessible?
    assert notice.email_enabled?
    private_project.project_memberships.find_by!(user: users(:two)).destroy!
    assert_not notice.accessible?
    assert_not notice.email_enabled?
    sign_in_as users(:two)
    get mentions_studio_notifications_path(@studio)
    assert_select ".mention-excerpt", count: 0
    patch studio_notification_path(@studio, notice)
    assert_response :not_found
    Notification.deliver_pending
    assert notice.reload.suppressed_at
    assert_no_difference "Notification.count" do
      saved.update!(body: saved.body + " later", mention_references: saved.mention_references)
    end
    assert_raises ActiveRecord::RecordInvalid do
      text = reference["text"]
      saved.update!(body: "#{text} #{text}", mention_references: [ reference, reference(start: text.length + 1) ])
    end
    saved.reload
    saved.destroy!
    assert_not notice.reload.accessible?
  end

  test "comments_positive rollback content references and events on notification failure" do
    saved = comment
    old_body = saved.body
    old_refs = saved.mention_occurrences.map(&:reference)
    # A failing callback simulates an outbox insert failure after content was written.
    failure = ->(record) { raise ActiveRecord::RecordInvalid, record }
    Notification.set_callback(:create, :before, failure)
    begin
      assert_raises(ActiveRecord::RecordInvalid) { comment }
      assert_raises(ActiveRecord::RecordInvalid) do
        saved.update!(body: reference(@self)["text"], mention_references: [ reference(@self) ])
      end
    ensure
      Notification.skip_callback(:create, :before, failure)
    end
    assert_equal 1, Comment.count
    assert_equal old_body, saved.reload.body
    assert_equal old_refs, saved.mention_occurrences.reload.map(&:reference)
    assert_equal 1, Notification.where(source: saved).count
  end

  test "comments_positive new chat ranges and legacy chat remain readable without backfill" do
    chat = Conversation.group_for(@project)
    legacy = chat.messages.create!(user: users(:one), body: reference["text"], mention_ids: [ @person.id ])
    assert_empty legacy.mention_occurrences
    assert_equal @person.id, legacy.mentions.sole["person_id"]
    assert_no_difference [ "Mention.count", "Notification.count" ] do
      get studio_project_conversations_path(@studio, @project)
      assert_select "#message-#{legacy.id} mark", reference["text"]
    end
    assert_difference "Notification.mentions.count", 1 do
      post message_studio_project_conversation_path(@studio, @project, chat), params: { body: reference["text"], mention_references: [ reference ].to_json }
      assert_response :redirect
    end
    assert_equal @person.id, Message.last.mention_occurrences.sole.person_id
  end

  test "comments_negative malformed metadata and invalid content never write" do
    path = studio_project_comments_path(@studio, @project, task_id: @task)
    bad = [ "{", "null", "{}", [ reference.merge("field" => "title") ].to_json,
      [ reference.merge("start" => -1) ].to_json, [ reference.merge("end" => 1000) ].to_json,
      [ reference.merge("person_id" => "2") ].to_json, [ reference.merge("text" => "@Wrong") ].to_json,
      [ reference.merge("end" => reference["end"] - 1) ].to_json,
      [ reference, reference ].to_json, [ nil ].to_json ]
    bad.each do |metadata|
      assert_no_difference [ "Comment.count", "Mention.count", "Notification.count" ] do
        post path, params: { comment: { body: reference["text"], mention_references: metadata } }
        assert_response :unprocessable_entity
        assert_select "[role=alert]", text: /MENTION_INVALID/
      end
    end
    assert_no_difference [ "Comment.count", "Mention.count", "Notification.count" ] do
      post path, params: { comment: { body: reference["text"] + "x" * 4000, mention_references: [ reference ].to_json } }
      assert_response :unprocessable_entity
      assert_select "textarea", text: /#{Regexp.escape(reference['text'])}/
      assert_select "input[name='comment[mention_references]'][value=?]", [ reference ].to_json
    end
  end

  test "comments_negative outsider guest revoked and cross studio recipients are forbidden" do
    outsider = Studio.create!(name: "Other").people.create!(name: "Secret", email_address: "secret@example.test")
    guest = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    @project.engagements.create!(person: guest, role: "Guest", accepted_at: Time.current, access_until: 1.day.from_now)
    revoked = @person
    @studio.memberships.find_by!(user: users(:two)).destroy!
    [ outsider, guest, revoked ].each do |person|
      assert_no_difference [ "Comment.count", "Mention.count", "Notification.count" ] do
        post studio_project_comments_path(@studio, @project, task_id: @task), params: { comment: { body: reference(person)["text"], mention_references: [ reference(person) ].to_json } }
        assert_response :unprocessable_entity
        assert_select "[role=alert]", text: /MENTION_FORBIDDEN/
      end
    end
  end
  # @covers COLLABORATIVE_MENTIONS.compose
  # @covers COLLABORATIVE_MENTIONS.identity
  # @covers COLLABORATIVE_MENTIONS.audience
  test "content_positive all collaborative fields persist identities and deliver actionable mentions" do
    client = @studio.clients.create!(name: "Client")
    guest_person = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = @project.engagements.create!(person: guest_person, role: "Review", currency: @studio.currency, access_until: 1.day.from_now, accepted_at: Time.current)
    deliverable = @project.deliverables.create!(title: "Output")
    submission = deliverable.submissions.create!(user: users(:one), artifacts: [ Artifact.new(url: "https://example.test/work") ])
    decision = @project.decisions.create!(statement: "Ship", user: users(:one))
    entry = @project.money_entries.create!(title: "Cost", direction: "cost", committed_amount: 20, actor: users(:one))
    records = [
      [ @project, %w[title mission done_when_text] ],
      [ Phase.new(project: @project, title: "Phase"), %w[title] ],
      [ Milestone.new(project: @project, title: "Milestone"), %w[title] ],
      [ deliverable, %w[title] ], [ decision, %w[statement] ],
      [ DecisionChange.new(decision: decision, user: users(:one), action: "updated", previous_statement: "Before", statement: "After"), %w[body] ],
      [ engagement, %w[brief session_details terms] ], [ submission, %w[body] ],
      [ submission.build_review(user: users(:one), outcome: "approved"), %w[body] ],
      [ WorkDependency.new(studio: @studio, prerequisite: @task, dependent: deliverable, user: users(:one)), %w[explanation] ],
      [ ImpactNote.new(project: @project, subject: @task, user: users(:one)), %w[body] ],
      [ client, %w[notes] ], [ guest_person, %w[notes] ],
      [ entry, %w[title] ], [ MoneyChange.new(money_entry: entry, user: users(:one)), %w[note] ],
      [ Settlement.new(money_entry: entry, user: users(:one), amount: 1, occurred_on: @studio.today, request_key: SecureRandom.uuid), %w[reference] ]
    ]
    records.each do |record, fields|
      fields.each { |field| record.public_send("#{field}=", reference["text"]) }
      record.change_note = "Changed" if record.is_a?(MoneyEntry)
      record.mention_references = fields.map { |field| reference.merge("field" => field) }
      record.save!
      assert_equal fields.sort, record.mention_occurrences.pluck(:field).sort, record.class.name
      notice = Notification.mentions.find_by!(source: record, user: users(:two))
      assert notice.accessible?, record.class.name
      assert_predicate notice.destination, :present?
      fields.each do |field|
        assert_includes ApplicationController.helpers.formatted_mention_body(record, field), "data-person-id=\"#{@person.id}\""
      end
    end
    get edit_studio_project_path(@studio, @project)
    assert_response :success
    assert_select "[data-controller=mentions]", minimum: 3
    get studio_project_new_work_item_path(@studio, @project, kind: "phases")
    assert_select "[data-controller=mentions]"
    get new_studio_project_decision_path(@studio, @project)
    assert_select "[data-controller=mentions]"
    get edit_studio_person_path(@studio, guest_person)
    assert_select "[data-controller=mentions]"
    get edit_studio_client_path(@studio, client)
    assert_select "[data-controller=mentions]"
  end

  test "content_positive normalized Unicode criteria phases and numbered children retain selected occurrences" do
    template = Template.create!(studio: @studio, key: SecureRandom.uuid, name: "Blank", category: "Test", structure: { phases: [], milestones: [], deliverables: [] })
    text = reference["text"]
    raw = "\n  🎬 #{text} \n\n  Second #{text}  \n"
    # Compute offsets from UTF-16 prefixes rather than Ruby character positions.
    refs = raw.enum_for(:scan, /#{Regexp.escape(text)}/).map { reference(start: raw[0...Regexp.last_match.begin(0)].encode("UTF-16LE").bytesize / 2).merge("field" => "done_when_text") }
    project = @studio.projects.create!(title: "  #{text}  ", done_when_text: raw, mention_references: [ reference(start: 2).merge("field" => "title"), *refs ])
    project.reload.mention_occurrences.each do |mention|
      assert_equal text, Mention.slice(project.mention_text(mention.field), mention.start, mention.finish)
    end
    child_template = template.dup
    child_template.key = SecureRandom.uuid
    child_template.save!
    phase_raw = "\n  #{text}  \nPlain\n"
    post studio_projects_path(@studio), params: { template_id: template.id, project: { title: "Expanded" }, phase_names: phase_raw,
      phase_mentions: [ reference(start: 3).merge("field" => "title") ].to_json, subprojects: "yes",
      children: { "0" => { template_id: child_template.id, title: "  #{text}  ", count: 2, mention_references: [ reference(start: 2).merge("field" => "title") ].to_json } } }
    assert_response :redirect, response.body
    expanded = @studio.projects.find_by!(title: "Expanded")
    assert_equal @person.id, expanded.phases.first.mention_occurrences.sole.person_id
    assert_equal [ "#{text} 1", "#{text} 2" ], expanded.children.order(:id).pluck(:title)
    expanded.children.each { |child| assert_equal @person.id, child.mention_occurrences.sole.person_id }
    assert_empty expanded.phases.last.mention_occurrences
  end

  test "content_positive guest mentions are limited to the accepted engagement and shared deliverable" do
    guest = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = @project.engagements.create!(person: guest, role: "Review", access_until: 1.day.from_now, accepted_at: Time.current, currency: @studio.currency)
    ref = reference(guest).merge("field" => "brief")
    engagement.update!(brief: ref["text"], mention_references: [ ref ])
    notice = Notification.mentions.find_by!(source: engagement, engagement: engagement)
    assert notice.accessible?
    deliverable = @project.deliverables.create!(title: "Output")
    submission = deliverable.submissions.new(user: users(:one), body: ref["text"], artifacts: [ Artifact.new(url: "https://example.test/output") ], mention_references: [ ref.merge("field" => "body") ])
    assert_not submission.valid?
    share = engagement.deliverable_shares.create!(deliverable: deliverable)
    submission.save!
    notice = Notification.mentions.find_by!(source: submission, engagement: engagement)
    assert notice.accessible?
    share.destroy!
    assert_not notice.accessible?
    engagement.close!
    assert_not Notification.mentions.find_by!(source: engagement, engagement: engagement).accessible?
  end

  test "invariant_auth_scope private project and cross project dependencies intersect readers" do
    private_project = @studio.projects.create!(title: "Private", visibility: "private", plan_actor: users(:one))
    record = private_project.milestones.new(title: reference["text"], mention_references: [ reference.merge("field" => "title") ])
    assert_not record.valid?
    assert_match /MENTION_FORBIDDEN/, record.errors.full_messages.join
    edge = WorkDependency.new(studio: @studio, prerequisite: private_project.tasks.create!(title: "Secret"), dependent: @task, user: users(:one), explanation: reference["text"], mention_references: [ reference.merge("field" => "explanation") ])
    assert_not edge.valid?
    assert_not edge.mentionable_people.exists?(@person.id)
  end

  test "invariant_derive_ownership ignores submitted project studio and author on directory notes" do
    post studio_people_path(@studio), params: { person: { name: "New", email_address: "new@example.test", notes: reference["text"], studio_id: Studio.create!(name: "Other").id, user_id: users(:two).id, mention_references: [ reference.merge("field" => "notes") ].to_json } }
    assert_response :redirect
    person = @studio.people.find_by!(email_address: "new@example.test")
    assert_nil person.user_id
    assert_equal @studio.id, Notification.find_by!(source: person).studio_id
  end

  test "invariant_cross_studio rejects foreign references without content or events" do
    outsider = Studio.create!(name: "Other").people.create!(name: "Outside", email_address: "outside@example.test")
    assert_no_difference [ "Person.count", "Mention.count", "Notification.count" ] do
      post studio_people_path(@studio), params: { person: { name: "New", email_address: "new@example.test", notes: reference(outsider)["text"], mention_references: [ reference(outsider).merge("field" => "notes") ].to_json } }
      assert_response :unprocessable_entity
    end
  end

  test "invariant_atomic invalid phases roll back expanded projects and notifications" do
    template = Template.create!(studio: @studio, key: SecureRandom.uuid, name: "Blank", category: "Test", structure: { phases: [], milestones: [], deliverables: [] })
    assert_no_difference [ "Project.count", "Mention.count", "Notification.count" ] do
      post studio_projects_path(@studio), params: { template_id: template.id, project: { title: reference["text"], mention_references: [ reference.merge("field" => "title") ].to_json }, phase_names: "Duplicate\nDuplicate" }
      assert_response :unprocessable_entity
    end
  end

  test "invariant_secret_handling picker uses studio emails and escapes note content" do
    @person.update!(email_address: "visible@example.test")
    get new_studio_person_path(@studio)
    assert_select "[data-person-id=?]", @person.id, text: @person.studio_name
    assert_select "[data-person-id=?] small", @person.id, count: 0
    @self.user.update!(name: @person.studio_name)
    get new_studio_person_path(@studio)
    assert_select "[data-person-id=?] small", @person.id, text: "visible@example.test"
    assert_select "[data-person-id=?] small", @person.id, text: users(:two).email_address, count: 0
    @person.update!(notes: "<script>alert(1)</script> #{reference['text']}")
    get studio_person_path(@studio, @person)
    assert_select "script", text: "alert(1)", count: 0
  end

  test "invariant_retain_history revoked mentions remain text and deletion hides inbox" do
    @person.update!(notes: reference["text"], mention_references: [ reference.merge("field" => "notes") ])
    notice = Notification.find_by!(source: @person)
    @studio.memberships.find_by!(user: users(:two)).destroy!
    assert_not notice.accessible?
    assert_equal reference["text"], @person.reload.notes
    assert_equal 1, @person.mention_occurrences.count
    @person.destroy!
    assert_not notice.reload.accessible?
  end

  test "invariant_test_isolation notification delivery stays in the test adapter" do
    assert_equal "test", Rails.env
    assert_equal :test, ActionMailer::Base.delivery_method
    assert_match /studioos_test/, ActiveRecord::Base.connection_db_config.database
  end
  test "content_positive context criteria and money reasons survive their HTTP save paths" do
    @project.update!(context: { "fields" => [ "Audience" ], "values" => {} })
    ref = reference.merge("field" => "context:Audience")
    patch studio_project_path(@studio, @project), params: { project: { title: @project.title, mention_references: [ ref ].to_json }, field_values: { "Audience" => ref["text"] } }
    assert_response :redirect
    assert_equal @person.id, @project.reload.mention_occurrences.sole.person_id
    get studio_project_path(@studio, @project)
    assert_select "mark[data-person-id=?]", @person.id
    get edit_studio_project_path(@studio, @project)
    assert_response :success
    assert_select 'textarea[name="field_values[Audience]"]', text: ref["text"]

    post studio_project_money_entries_path(@studio, @project), params: { money_entry: { title: reference["text"], direction: "cost", committed_amount: 20, mention_references: [ reference.merge("field" => "title") ].to_json } }
    assert_response :redirect
    entry = @project.money_entries.last
    patch studio_project_money_entry_path(@studio, @project, entry), params: { money_entry: { committed_amount: 25, change_note: reference["text"], mention_references: [ reference.merge("field" => "title"), reference.merge("field" => "change_note") ].to_json } }
    assert_response :redirect
    assert_equal "note", entry.money_changes.order(:id).last.mention_occurrences.sole.field
    post settle_studio_project_money_entry_path(@studio, @project, entry), params: { settlement: { amount: 1, occurred_on: @studio.today, reference: reference["text"], request_key: SecureRandom.uuid, mention_references: [ reference.merge("field" => "reference") ].to_json } }
    assert_response :redirect
    settlement = entry.settlements.last
    post reverse_studio_project_money_entry_path(@studio, @project, entry), params: { settlement_id: settlement.id, reason: reference["text"], mention_references: [ reference.merge("field" => "reference"), reference.merge("field" => "reversal_reason") ].to_json }
    assert_response :redirect
    assert_equal %w[reference reversal_reason], settlement.reload.mention_occurrences.pluck(:field).sort
  end

  test "content_positive guest ready events coalesce and rejected submissions retain composition" do
    person = @studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = @project.engagements.create!(person: person, kind: "client", role: "Review", access_until: 1.day.from_now, accepted_at: Time.current, currency: @studio.currency)
    deliverable = @project.deliverables.create!(title: "Output")
    engagement.deliverable_shares.create!(deliverable: deliverable)
    ref = reference(person)
    post studio_project_submission_path(@studio, @project, deliverable), params: { body: ref["text"], mention_references: [ ref ].to_json }
    assert_response :unprocessable_entity
    assert_select "textarea[name=body]", text: ref["text"]
    assert_select "input[name=mention_references][value=?]", [ ref ].to_json
    post studio_project_submission_path(@studio, @project, deliverable), params: { body: ref["text"], links: "https://example.test/output", mention_references: [ ref ].to_json }
    assert_response :redirect
    source = deliverable.submissions.last
    assert_equal 1, Notification.where(source: source, engagement: engagement).count
    assert Notification.find_by!(source: source, engagement: engagement).mention?
  end

  test "content_positive reusable plain names never infer mention identities" do
    template = Template.create!(studio: @studio, key: SecureRandom.uuid, name: "Plain", category: "Test", structure: { phases: [ reference["text"] ], milestones: [ reference["text"] ], deliverables: [ reference["text"] ] })
    project = template.instantiate(studio: @studio, attributes: { title: reference["text"] }, phase_names: reference["text"], actor: users(:one))
    assert_predicate project, :persisted?
    [ project, *project.phases, *project.milestones, *project.deliverables ].each { |record| assert_empty record.mention_occurrences }
    project.update!(title: "  Plain  ")
    assert_equal "Plain", project.reload.title
  end
end
