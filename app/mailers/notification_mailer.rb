# @impl REPEAT_COLLABORATION.delivery
# @impl STUDIO_CLIENTS.privacy
# @impl STUDIO_CLIENTS.ui
class NotificationMailer < ApplicationMailer
  def attention(notification)
    @notification = notification
    subject_parts = [ notification.label, notification.linked_project&.title, "Briofolk" ].compact_blank
    mail(**studio_sender(notification.studio), to: notification.email_address, subject: subject_parts.join(" · "))
  end
end
