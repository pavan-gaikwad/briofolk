require "test_helper"

class RepeatCollaborationConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  # @covers REPEAT_COLLABORATION.team
  # @covers REPEAT_COLLABORATION.return
  test "concurrent ownership handover and return redemption each succeed once" do
    studio = Studio.create!(name: "Concurrent repeat")
    studio.memberships.create!(user: users(:one))
    member = studio.memberships.create!(user: users(:two))
    results = race do
      Studio.find(studio.id).transfer_ownership!(actor: users(:one), membership_id: member.id)
    end
    assert_equal [ :ok, :rejected ], results.sort
    assert_equal 1, studio.memberships.where(role: "owner").count
    assert studio.owner?(users(:two))
    project = studio.projects.create!(title: "Return")
    person = studio.people.create!(name: "Guest", email_address: "race@example.test")
    guest = project.engagements.create!(person: person, role: "Return", access_until: 1.day.from_now)
    guest.accept!(guest.issue!)
    token = GuestReturnLink.issue_for(guest)
    link_id = GuestReturnLink.from_token!(token).id
    results = race { GuestReturnLink.find(link_id).redeem! }
    assert_equal [ :ok, :rejected ], results.sort
    assert_equal 2, guest.guest_sessions.count
  ensure
    guest&.guest_return_links&.delete_all
    guest&.guest_sessions&.delete_all
    guest&.conversation&.destroy!
    MoneyChange.where(money_entry_id: guest&.money_entry&.id).delete_all
    guest&.money_entry&.reload&.destroy!
    guest&.reload&.destroy!
    project&.reload&.destroy!
    studio&.reload&.destroy!
  end

  private
    def race
      ready, go = Queue.new, Queue.new
      threads = 2.times.map do
        Thread.new do
          ActiveRecord::Base.connection_pool.with_connection do
            ready << true
            go.pop
            begin
              yield
              :ok
            rescue ActiveRecord::RecordNotFound
              :rejected
            end
          end
        end
      end
      2.times { ready.pop }
      2.times { go << true }
      threads.map(&:value)
    end
end
