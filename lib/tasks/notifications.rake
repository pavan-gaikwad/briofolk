# @impl REPEAT_COLLABORATION.delivery
namespace :notifications do
  desc "Deliver one batch of pending activity emails"
  task deliver: :environment do
    Notification.deliver_pending
  end

  desc "Run the durable activity-email worker"
  task work: :environment do
    stopping = false
    %w[TERM INT].each { |signal| Signal.trap(signal) { stopping = true } }
    until stopping
      Rails.application.executor.wrap { Notification.deliver_pending }
      FileUtils.touch(Rails.root.join("tmp/notification-worker.heartbeat"))
      10.times { break if stopping; sleep 1 }
    end
  end
end
