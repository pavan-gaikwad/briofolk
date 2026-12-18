require "test_helper"

class ProjectChatTest < ActionDispatch::IntegrationTest
  setup do
    @studio = Studio.create!(name: "Window Studio")
    @studio.memberships.create!(user: users(:one))
    @studio.memberships.create!(user: users(:two))
    @project = @studio.projects.create!(title: "River")
    @person = @studio.people.create!(name: "Nila Shah", email_address: "nila@example.test")
    @guest = @project.engagements.create!(person: @person, role: "Vocals", access_until: 1.day.from_now)
    @session = open_session
    @session.post guest_invitation_path, params: { token: @guest.issue! }
    @chat = Conversation.group_for(@project)
    sign_in_as users(:one)
  end

  test "shared chat supports mentions notifications guest replies and private isolation" do
    @guest.conversation.messages.create!(user: users(:one), body: "Private agreement")
    get studio_project_conversations_path(@studio, @project)
    assert_response :success
    assert_select ".project-group-chat", count: 1
    assert_select ".chat-message", text: /Private agreement/, count: 0
    assert_equal @chat, Conversation.group_for(@project)

    post message_studio_project_conversation_path(@studio, @project, @chat),
      params: { body: "Hello @Nila Shah <script>alert(1)</script>", mention_ids: [ @person.id ] }, as: :json
    assert_response :success
    assert_includes response.parsed_body["html"], "chat-mention"
    assert_not_includes response.parsed_body["html"], "<script>"
    message = @chat.messages.last
    notification = Notification.find_by!(source: message, engagement: @guest)
    assert_equal "Mentioned you", notification.label
    assert_includes notification.destination, "chat_project_id=#{@project.id}"

    @session.get guest_room_path(chat_project_id: @project.id)
    assert_equal 200, @session.response.status
    assert_not_includes @session.response.body, "Private agreement"
    member = @studio.people.find_by!(user: users(:two))
    @session.post message_guest_room_path(chat_project_id: @project.id),
      params: { body: "Ready @#{member.studio_name}", mention_ids: [ member.id ], links: "https://example.com/take" }, as: :json
    assert_equal 200, @session.response.status
    reply = @chat.messages.last
    assert_equal @guest, reply.engagement
    assert_equal "Mentioned you", Notification.find_by!(source: reply, user: users(:two)).label
    assert reply.artifacts.first.visible_to_guest?(@guest)
    assert_not @guest.conversation.messages.last.artifacts.any?
    @session.get messages_guest_room_path(chat_project_id: @project.id), params: { after_id: message.id }
    assert_includes @session.response.body, "Ready"
    assert_not_includes @session.response.body, "Hello"
  end

  test "foreign projects invalid mentions and revoked access cannot reach group messages" do
    foreign = @studio.projects.create!(title: "Private project")
    outsider = @studio.people.create!(name: "Outsider", email_address: "outsider@example.test")
    assert_no_difference "Message.count" do
      post message_studio_project_conversation_path(@studio, @project, @chat),
        params: { body: "Hi @Outsider", mention_ids: [ outsider.id ] }, as: :json
      assert_response :unprocessable_entity
      @session.post message_guest_room_path(chat_project_id: foreign.id), params: { body: "Intrusion" }, as: :json
      assert_equal 404, @session.response.status
    end
    @session.get messages_guest_room_path(chat_project_id: foreign.id)
    assert_equal 404, @session.response.status
    assert_not_includes @chat.mentionable_people, outsider
    @guest.close!
    assert_not_includes @chat.mentionable_people, @person
    @session.get messages_guest_room_path(chat_project_id: @project.id)
    assert_equal 404, @session.response.status
    assert_no_difference "Message.count" do
      @session.post message_guest_room_path(chat_project_id: @project.id), params: { body: "Too late" }, as: :json
      assert_equal 404, @session.response.status
    end
  end
end
