require "test_helper"

# @covers STUDIO_CLIENTS.registry
class ClientTest < ActiveSupport::TestCase
  setup do
    @studio = Studio.create!(name: "Client Model Studio")
  end

  test "normalizes and validates a studio client" do
    client = @studio.clients.create!(name: "  Apple  ", notes: "A" * 4000)
    assert_equal "Apple", client.name
    assert client.valid?
    assert_not @studio.clients.new(name: " ").valid?
    assert_not @studio.clients.new(name: "A" * 101).valid?
    assert_not @studio.clients.new(name: "Valid", notes: "A" * 4001).valid?
  end

  test "names are case insensitive unique per studio including archived clients" do
    @studio.clients.create!(name: "Apple", archived_at: Time.current)
    duplicate = @studio.clients.new(name: " apple ")
    assert_not duplicate.valid?
    assert duplicate.errors.of_kind?(:name, :taken)
    other = Studio.create!(name: "Other Client Model Studio")
    assert other.clients.create!(name: "APPLE")
  end

  test "database uniqueness prevents competing duplicate writes" do
    now = Time.current
    @studio.clients.insert_all!([ { name: "Apple", public_id: Client.generate_public_id, created_at: now, updated_at: now } ])
    assert_raises ActiveRecord::RecordNotUnique do
      @studio.clients.insert_all!([ { name: "APPLE", public_id: Client.generate_public_id, created_at: now, updated_at: now } ])
    end
  end

  test "archive and restore retain the record" do
    client = @studio.clients.create!(name: "Apple")
    assert_no_difference("Client.count") { client.archive! }
    assert client.archived?
    assert_no_difference("Client.count") { client.restore! }
    assert_not client.archived?
  end
end
