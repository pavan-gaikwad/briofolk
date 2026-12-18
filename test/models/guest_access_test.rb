require "test_helper"

# @covers GUEST_COLLABORATION.access
class GuestAccessTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "concurrent invitation acceptance creates one guest session" do
    studio = Studio.create!(name: "Guest concurrency")
    project = studio.projects.create!(title: "River")
    person = studio.people.create!(name: "Guest", email_address: "guest@example.test")
    engagement = project.engagements.create!(person: person, role: "Vocalist", access_until: 1.day.from_now)
    token = engagement.issue!
    ready, start = Queue.new, Queue.new
    threads = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          copy = Engagement.find(engagement.id)
          ready << true
          start.pop
          begin
            copy.accept!(token)
            :accepted
          rescue ActiveRecord::RecordNotFound
            :rejected
          end
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    assert_equal [ :accepted, :rejected ], threads.map(&:value).sort
    assert_equal 1, engagement.guest_sessions.count
  ensure
    engagement&.guest_sessions&.delete_all
    engagement&.conversation&.destroy!
    MoneyChange.where(money_entry_id: engagement&.money_entry&.id).delete_all
    engagement&.money_entry&.reload&.destroy!
    engagement&.reload&.destroy!
    project&.reload&.destroy!
    studio&.reload&.destroy!
  end
end
