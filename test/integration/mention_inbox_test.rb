require "test_helper"

class MentionInboxTest < ActionDispatch::IntegrationTest
  test "member mentions have their own inbox count and source destination" do
    studio = Studio.create!(name: "Attention studio")
    studio.memberships.create!(user: users(:one))
    studio.memberships.create!(user: users(:two))
    project = studio.projects.create!(title: "River")
    person = studio.people.find_by!(user: users(:one))
    chat = Conversation.group_for(project)
    mentioned = chat.messages.create!(user: users(:two), body: "@#{person.studio_name} please approve the plan", mention_ids: [ person.id ])
    fyi = chat.messages.create!(user: users(:two), body: "The files are uploaded")
    sign_in_as users(:one)
    get studio_project_path(studio, project)
    assert_select "a[aria-label='Mentions (1)']"
    assert_select "a[aria-label='Notifications (1)']"
    get mentions_studio_notifications_path(studio)
    assert_response :success
    assert_select "h1", "Mentions"
    assert_select ".mention-excerpt", text: /please approve the plan/
    assert_select ".work-list li", count: 1
    get studio_notifications_path(studio)
    assert_select ".work-list li", count: 1
    assert_not_includes response.body, "Mentioned you"
    notification = Notification.find_by!(source: mentioned, user: users(:one))
    patch studio_notification_path(studio, notification)
    assert_redirected_to studio_project_conversations_path(studio, project, anchor: "message-#{mentioned.id}")
    assert notification.reload.read_at
    assert_nil Notification.find_by!(source: fyi, user: users(:one)).read_at
    get studio_project_path(studio, project)
    assert_select "a[aria-label='Mentions (0)']"
  end

  test "all tags notify only the conversation audience and retain read mentions" do
    studio = Studio.create!(name: "All hands")
    studio.memberships.create!(user: users(:one))
    studio.memberships.create!(user: users(:two))
    project = studio.projects.create!(title: "River")
    person = studio.people.create!(name: "Nila Shah", email_address: "nila@example.test")
    guest = project.engagements.create!(person: person, role: "Vocals", accepted_at: Time.current, access_until: 1.day.from_now)
    other = studio.projects.create!(title: "Other")
    outsider = other.engagements.create!(person: person, role: "Other room", accepted_at: Time.current, access_until: 1.day.from_now)
    chat = Conversation.group_for(project)
    message = chat.messages.create!(user: users(:two), body: "@all, please check the plan", mention_ids: [ "all" ])
    assert message.mentions_all?
    notices = Notification.where(source: message)
    assert notices.all?(&:mention?)
    assert_equal [ users(:one).id ], notices.where.not(user_id: nil).pluck(:user_id)
    assert_equal [ guest.id ], notices.where.not(engagement_id: nil).pluck(:engagement_id)
    assert_not notices.exists?(engagement: outsider)
    private_chat = project.conversations.create!(title: "Core only")
    private_message = private_chat.messages.create!(user: users(:two), body: "Hello @ALL!")
    assert_not Notification.where(source: private_message).where.not(engagement_id: nil).exists?
    %w[email@all.com @allison @all-hands].each do |body|
      assert_not chat.messages.build(body: body).mentions_all?
    end
    notice = notices.find_by!(user: users(:one))
    notice.update!(read_at: Time.current)
    sign_in_as users(:one)
    get mentions_studio_notifications_path(studio)
    assert_select ".mention-excerpt", text: /please check the plan/
    assert_select ".work-list", text: /Read/
  end

  test "explicit self tags reach member and guest mentions without notifying ordinary self messages" do
    studio = Studio.create!(name: "Self mentions")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "River")
    person = studio.people.find_by!(user: users(:one))
    chat = Conversation.group_for(project)
    message = chat.messages.create!(user: users(:one), body: "@#{person.studio_name} follow up", mention_ids: [ person.id ])
    assert Notification.mentions.exists?(source: message, user: users(:one))
    sign_in_as users(:one)
    get mentions_studio_notifications_path(studio)
    assert_select ".mention-excerpt", text: /follow up/
    %w[Hello @all].each do |body|
      ordinary = chat.messages.create!(user: users(:one), body: body)
      assert_not Notification.exists?(source: ordinary, user: users(:one))
    end
    guest_person = studio.people.create!(name: "Nila Shah", email_address: "nila@example.test")
    guest = project.engagements.create!(person: guest_person, role: "Vocals", accepted_at: Time.current, access_until: 1.day.from_now)
    guest_message = chat.messages.create!(engagement: guest, body: "@Nila Shah follow up", mention_ids: [ guest_person.id ])
    assert Notification.for_guest(guest).mentions.exists?(source: guest_message)
    ordinary = chat.messages.create!(engagement: guest, body: "My progress update")
    assert_not Notification.exists?(source: ordinary, engagement: guest)
  end

  test "guest mention inbox excludes FYI and loses access when revoked" do
    studio = Studio.create!(name: "Guest studio")
    studio.memberships.create!(user: users(:one))
    project = studio.projects.create!(title: "River")
    person = studio.people.create!(name: "Nila Shah", email_address: "nila@example.test")
    guest = project.engagements.create!(person: person, role: "Vocals", access_until: 1.day.from_now)
    post guest_invitation_path, params: { token: guest.issue! }
    chat = Conversation.group_for(project)
    message = chat.messages.create!(user: users(:one), body: "@Nila Shah can you review?", mention_ids: [ person.id ])
    chat.messages.create!(user: users(:one), body: "Mix uploaded")
    get mentions_guest_room_path
    assert_response :success
    assert_select ".work-list li", count: 1
    assert_select ".mention-excerpt", text: /can you review/
    get notifications_guest_room_path
    assert_select ".work-list li", count: 1
    notice = Notification.find_by!(source: message, engagement: guest)
    patch notification_guest_room_path(notification_id: notice.id)
    assert_redirected_to guest_room_path(chat_project_id: project.id, anchor: "message-#{message.id}")
    guest.close!
    get mentions_guest_room_path
    assert_response :not_found
  end
end
