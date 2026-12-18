require "test_helper"

# @covers STUDIO_CLIENTS.people
# @covers STUDIO_CLIENTS.affiliation
class PersonTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "People Model Studio")
  end

  test "normalizes studio-local email and validates directory fields" do
    person = @studio.people.create!(name: "  Maya  ", email_address: " MAYA@Example.Test ", phone: "1" * 40, notes: "n" * 4000)
    assert_equal "Maya", person.name
    assert_equal "maya@example.test", person.email_address
    assert_not @studio.people.new(name: " ", email_address: "bad").valid?
    assert_not @studio.people.new(name: "Maya", email_address: "m@example.test", phone: "1" * 41).valid?
    assert_not @studio.people.new(name: "Maya", email_address: "m@example.test", notes: "n" * 4001).valid?
  end

  test "email is unique per studio but reusable in another studio" do
    @studio.people.create!(name: "Maya", email_address: "maya@example.test")
    duplicate = @studio.people.new(name: "Other", email_address: " MAYA@example.test ")
    assert_not duplicate.valid?
    other = Studio.create!(name: "Other People Studio")
    assert other.people.create!(name: "Maya", email_address: "MAYA@example.test")
  end

  test "contact client must share the studio" do
    other = Studio.create!(name: "Foreign Client Studio")
    person = @studio.people.new(name: "Maya", email_address: "maya@example.test", client: other.clients.create!(name: "Foreign"))
    assert_not person.valid?
    assert_includes person.errors[:client], "must belong to this studio"
  end

  test "studio display uses membership name and the one stored active email" do
    user = users(:one)
    membership = @studio.memberships.create!(user: user, display_name: "Studio Mira")
    person = membership.person
    person.update!(email_address: "studio@example.test")
    assert_equal "Studio Mira", person.studio_name
    assert_equal "studio@example.test", person.studio_email
    assert_equal "studio@example.test", membership.notification_email
  end
end
