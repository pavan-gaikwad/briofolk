require "test_helper"

# @covers STUDIO_FOUNDATION.invites
class InvitationTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "concurrent acceptance creates exactly one membership and rejects replay" do
    studio = Studio.create!(name: "Concurrency check")
    user = users(:two)
    invitation = studio.invitations.new(email_address: user.email_address)
    token = invitation.issue
    ready = Queue.new
    start = Queue.new
    results = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          copy = Invitation.find(invitation.id)
          ready << true
          start.pop
          begin
            copy.accept!(user, token: token)
            :accepted
          rescue ActiveRecord::RecordNotFound
            :rejected
          end
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    assert_equal [ :accepted, :rejected ], results.map(&:value).sort
    assert_equal 1, studio.memberships.count
    assert_equal 1, studio.people.count
  ensure
    studio&.destroy!
  end

  test "an already loaded invitation cannot accept its token after renewal" do
    studio = Studio.create!(name: "Renewal check")
    user = users(:two)
    invitation = studio.invitations.new(email_address: user.email_address)
    old_token = invitation.issue
    loaded = Invitation.find(invitation.id)
    invitation.issue
    assert_raises(ActiveRecord::RecordNotFound) { loaded.accept!(user, token: old_token) }
    assert_empty studio.memberships
  ensure
    studio&.destroy!
  end
end
