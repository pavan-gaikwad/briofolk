# @covers PM_ASSISTANT.policy
# @covers PM_ASSISTANT.quota
require "test_helper"

class PmAssistantThreadTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @studio = Studio.create!(name: "PM", time_zone: "Chennai")
    @studio.memberships.create!(user: @user)
    @thread = @studio.pm_assistant_threads.create!(user: @user)
  end

  test "only studio members and same-studio project anchors are valid" do
    foreign = Studio.create!(name: "Other").projects.create!(title: "Foreign")
    assert_not @thread.update(project: foreign)
    assert_not @studio.pm_assistant_threads.build(user: users(:two)).valid?
    assert_equal [], @thread.display_messages
    assert_equal [], @thread.protocol_messages
    assert_match PublicId::PATTERN, @thread.public_id
    assert_not @studio.pm_assistant_available?
  end

  test "replacement, expiry, cancellation and replay invalidate tokens" do
    issue = -> { @thread.issue_confirmation!(tool_name: "test", arguments: { id: 1 }, summary: "Confirm", details: { label: "One" }) }
    old = issue.call
    token = issue.call
    refute_includes @thread.reload.pending_confirmation.to_json, token
    assert_nil @thread.verify_and_consume_confirmation!(old)
    assert_nil @thread.verify_and_consume_confirmation!("wrong")
    payload = @thread.verify_and_consume_confirmation!(token)
    assert_equal({ "id" => 1 }, payload.fetch("arguments"))
    assert_equal({ "label" => "One" }, payload.fetch("details"))
    assert_nil @thread.verify_and_consume_confirmation!(token)
    token = issue.call
    travel 10.minutes + 1.second do
      assert_nil @thread.verify_and_consume_confirmation!(token)
      assert_nil @thread.reload.pending_confirmation
    end
    token = issue.call
    @thread.clear_confirmation!
    assert_nil @thread.verify_and_consume_confirmation!(token)
  end

  test "availability needs studio opt-in and either configured key" do
    keys = %w[OPENAI_API_KEY PM_AGENT_API_KEY PM_AGENT_MONTHLY_TURN_LIMIT]
    previous = ENV.to_h.slice(*keys)
    keys.each { |key| ENV.delete(key) }
    @studio.update!(pm_assistant_enabled: true)
    refute @studio.pm_assistant_available?
    ENV["PM_AGENT_API_KEY"] = "secondary"
    assert @studio.pm_assistant_available?
    assert_equal "secondary", PmAgent.api_key
    ENV["OPENAI_API_KEY"] = "primary"
    assert_equal "primary", PmAgent.api_key
    @studio.update!(pm_assistant_enabled: false)
    refute @studio.pm_assistant_available?
    assert_equal 300, @studio.pm_assistant_monthly_limit
    ENV["PM_AGENT_MONTHLY_TURN_LIMIT"] = "25"
    assert_equal 25, @studio.pm_assistant_monthly_limit
  ensure
    keys.each { |key| ENV.delete(key) }
    ENV.update(previous)
  end

  test "monthly usage counts billable states after local midnight" do
    travel_to Time.utc(2026, 11, 30, 20) do
      runs = @thread.pm_assistant_runs
      PmAssistantRun::STATUSES.each { |status| runs.create!(user: @user, studio: @studio, status: status) }
      runs.create!(user: @user, studio: @studio, created_at: Time.utc(2026, 11, 30, 18, 29))
      assert_equal 3, PmAssistantRun.monthly_used_for(@studio)
      refute runs.build(user: users(:two), studio: @studio).valid?
    end
  end
end

class PmConfirmationConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "simultaneous consumers receive one authorized payload" do
    studio = Studio.create!(name: "Confirmation concurrency")
    studio.memberships.create!(user: users(:one))
    conversation = studio.pm_assistant_threads.create!(user: users(:one))
    token = conversation.issue_confirmation!(tool_name: "delete_or_archive_work", arguments: {}, summary: "Delete")
    ready, start = Queue.new, Queue.new
    workers = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          copy = PmAssistantThread.find(conversation.id)
          ready << true
          start.pop
          copy.verify_and_consume_confirmation!(token)
        end
      end
    end
    workers.size.times { ready.pop }
    workers.size.times { start << true }
    assert_equal 1, workers.map(&:value).compact.size
    assert_nil conversation.reload.pending_confirmation
  ensure
    studio&.destroy!
  end
end
