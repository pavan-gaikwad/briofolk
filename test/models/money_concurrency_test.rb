require "test_helper"

# @covers MONEY_TRACKING.settlements
# @covers MONEY_TRACKING.lines
class MoneyConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "concurrent payments cannot over settle one obligation" do
    studio = Studio.create!(name: "Money concurrency")
    project = studio.projects.create!(title: "River")
    entry = project.money_entries.create!(title: "Fee", committed_amount: "10000", actor: users(:one))
    ready, start = Queue.new, Queue.new
    results = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          copy = MoneyEntry.find(entry.id)
          ready << true
          start.pop
          begin
            copy.settle!({ amount: "6000", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: users(:one))
            :paid
          rescue ActiveRecord::RecordInvalid
            :rejected
          end
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    assert_equal [ :paid, :rejected ], results.map(&:value).sort
    assert_equal 6000, entry.reload.paid
    assert_equal 4000, entry.outstanding
  ensure
    Settlement.where(money_entry: entry).delete_all
    MoneyChange.where(money_entry: entry).delete_all
    entry&.reload&.destroy!
    project&.reload&.destroy!
    studio&.reload&.destroy!
  end
  test "agreement reduction and payment serialize on the same obligation" do
    studio = Studio.create!(name: "Agreement concurrency")
    project = studio.projects.create!(title: "River")
    person = studio.people.create!(name: "Singer", email_address: "singer@example.test")
    engagement = project.engagements.create!(person: person, role: "Vocals", agreed_amount: "10000", access_until: 1.day.from_now)
    entry = engagement.money_entry
    ready, start = Queue.new, Queue.new
    workers = [ :payment, :reduction ].map do |operation|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          ready << true
          start.pop
          begin
            if operation == :payment
              MoneyEntry.find(entry.id).settle!({ amount: "6000", occurred_on: Date.current, request_key: SecureRandom.uuid }, actor: users(:one))
            else
              copy = Engagement.find(engagement.id)
              copy.money_actor = users(:one)
              copy.update!(agreed_amount: "5000", money_note: "Scope reduced")
            end
            :saved
          rescue ActiveRecord::RecordInvalid
            :rejected
          end
        end
      end
    end
    2.times { ready.pop }
    2.times { start << true }
    assert_equal [ :rejected, :saved ], workers.map(&:value).sort
    assert_operator entry.reload.paid, :<=, entry.committed_value
  ensure
    Settlement.where(money_entry: entry).delete_all
    MoneyChange.where(money_entry: entry).delete_all
    entry&.reload&.destroy!
    engagement&.conversation&.destroy!
    engagement&.reload&.destroy!
    project&.reload&.destroy!
    studio&.reload&.destroy!
  end
end
