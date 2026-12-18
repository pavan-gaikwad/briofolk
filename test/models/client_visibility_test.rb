require "test_helper"

# @covers PROJECT_WORK.board
# @covers GUEST_COLLABORATION.room
# @covers COLLABORATIVE_MENTIONS.audience
# @covers REPEAT_COLLABORATION.notifications
# @covers REPEAT_COLLABORATION.delivery
class ClientVisibilityModelTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Design studio")
    @user = users(:one)
    @studio.memberships.create!(user: @user)
    @project = @studio.projects.create!(title: "Cover")
    @client = engagement("Reviewer")
  end

  test "visibility defaults off and can only be set at creation on supported owners" do
    assert_not_predicate @studio, :client_item_visibility_enabled?
    records = [ @project.tasks.build(title: "Proof"), @project.board_posts.build(title: "Cover", body: "Proof", user: @user),
      @project.artifacts.build(url: "https://example.test/cover") ]
    records.each do |item|
      assert_not_predicate item, :visible_to_clients?
      item.visible_to_clients = true
      assert_not item.valid?
      assert_includes item.errors.attribute_names, :visible_to_clients
    end
    @studio.update!(client_item_visibility_enabled: true)
    records.each do |item|
      item.save!
      assert_not item.update(visible_to_clients: false)
      assert_predicate item.reload, :visible_to_clients?
    end
    assert_not records.first.artifacts.build(url: "https://example.test/proof", visible_to_clients: true).valid?
  end

  test "guest authors and mention audiences require a live accepted client on the shared subject project" do
    @studio.update!(client_item_visibility_enabled: true)
    other = @studio.projects.create!(title: "Elsewhere")
    foreign = Studio.create!(name: "Second studio").projects.create!(title: "Other")
    blocked = [ engagement("Collaborator", kind: "collaborator"), engagement("Pending", accepted_at: nil),
      engagement("Expired", access_until: 1.day.ago), engagement("Closed", closed_at: Time.current),
      engagement("Outsider", project: other), engagement("Foreign", project: foreign) ]
    shared = [ @project.tasks.create!(title: "Task", visible_to_clients: true),
      @project.board_posts.create!(title: "Post", body: "Review", user: @user, visible_to_clients: true) ]
    shared.each do |item|
      reply = item.comments.build(project: @project, body: "Reply", engagement: @client)
      assert_predicate reply, :valid?
      assert_equal [ @client ], item.mention_guests.to_a
      assert_equal [ @client ], reply.mention_guests.to_a
      blocked.each do |guest|
        reply.engagement = guest
        assert_not reply.valid?, guest.role
      end
      reply.assign_attributes(user: @user, engagement: @client)
      assert_not reply.valid?
      reply.assign_attributes(user: nil, engagement: nil)
      assert_not reply.valid?
    end
    private_items = [ @project.tasks.create!(title: "Internal"), @project.board_posts.create!(title: "Internal", body: "Internal", user: @user),
      @project.artifacts.create!(url: "https://example.test/shared", visible_to_clients: true), @project.decisions.build ]
    private_items.each do |item|
      reply = item.comments.build(project: @project, body: "Reply", engagement: @client)
      assert_not reply.valid?
      assert_empty reply.mention_guests
    end
    @studio.update!(client_item_visibility_enabled: false)
    shared.each do |item|
      assert_empty item.mention_guests
      assert_not item.comments.build(project: @project, body: "Reply", engagement: @client).valid?
    end
  end

  test "FYI upgrades to mention, preserves privacy and stops delivery after revocation" do
    @studio.update!(client_item_visibility_enabled: true)
    second = engagement("Producer")
    text = "@#{@client.person.studio_name}"
    post = @project.board_posts.create!(title: "Approval", body: "#{text} confidential body", user: @user, visible_to_clients: true,
      mention_references: reference(@client.person))
    alert = Notification.for_guest(@client).where(source: post).sole
    assert_predicate alert, :mention?
    assert_equal "Mentioned you", alert.label
    assert_equal board_post_guest_room_path(post_id: post.to_param), alert.destination
    assert_not_includes NotificationMailer.attention(alert).body.decoded, "confidential body"
    person = @studio.people.find_by!(user: @user)
    reply = post.comments.create!(project: @project, engagement: @client, body: "@#{person.studio_name} confidential reply", mention_references: reference(person))
    member_alert = Notification.for_member(@studio, @user).where(source: reply).sole
    assert_predicate member_alert, :mention?
    assert_not_includes NotificationMailer.attention(member_alert).body.decoded, "confidential reply"
    assert_empty Notification.for_guest(@client).where(source: reply)
    guest_alert = Notification.for_guest(second).where(source: reply).sole
    assert_equal "Client commented", guest_alert.label
    assert_equal board_post_guest_room_path(post_id: post.to_param, anchor: "comment-#{reply.id}"), guest_alert.destination
    task = @project.tasks.create!(title: "Client task", visible_to_clients: true)
    note = task.comments.create!(project: @project, user: @user, body: text, mention_references: reference(@client.person))
    assert_empty Notification.where(user: @user, source: note)
    mentioned = Notification.for_guest(@client).where(source: note).sole
    assert_predicate mentioned, :mention?
    assert_equal guest_room_path(anchor: "shared-task-#{task.to_param}"), mentioned.destination
    assert_predicate guest_alert, :email_enabled?
    @studio.update!(client_item_visibility_enabled: false)
    assert_empty Notification.for_guest(second)
    assert_not guest_alert.email_enabled?
    Notification.deliver_pending
    assert_predicate guest_alert.reload, :suppressed_at?
    assert_includes Notification.for_member(@studio, @user), member_alert
  end

  test "task mentions use shared or assigned destinations and disappear when the task is deleted" do
    @studio.update!(client_item_visibility_enabled: true)
    text = "@#{@client.person.studio_name}"
    refs = reference(@client.person)
    task = @project.tasks.create!(title: "Review", description: text, mention_references: refs.map { |ref| ref.merge("field" => "description") }, visible_to_clients: true)
    alert = Notification.for_guest(@client).where(source: task).sole
    assert_equal guest_room_path(anchor: "shared-task-#{task.to_param}"), alert.destination
    assigned = @project.tasks.create!(title: text, mention_references: refs.map { |ref| ref.merge("field" => "title") }, visible_to_clients: true)
    assert_equal @client.person, assigned.assignee
    assert_equal guest_room_path(anchor: "guest-tasks"), Notification.for_guest(@client).where(source: assigned).sole.destination
    reply = task.comments.create!(project: @project, user: @user, body: "Check")
    task.update!(deleted_at: Time.current)
    assert_empty Notification.for_guest(@client).where(source: [ task, reply ])
    assert_empty @client.client_visible_tasks.where(id: task.id)
  end

  private
    include Rails.application.routes.url_helpers

    def reference(person)
      text = "@#{person.studio_name}"
      [ { "field" => "body", "start" => 0, "end" => text.length, "text" => text, "person_id" => person.id } ]
    end

    def engagement(name, project: @project, **options)
      person = project.studio.people.create!(name: name, email_address: "#{name.downcase}@example.test")
      project.engagements.create!(person: person, role: name, kind: "client", accepted_at: Time.current, access_until: 1.day.from_now, **options)
    end
end
