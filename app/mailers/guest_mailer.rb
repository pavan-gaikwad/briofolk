# @impl GUEST_COLLABORATION.access
# @impl STUDIO_CLIENTS.privacy
# @impl STUDIO_CLIENTS.ui
class GuestMailer < ApplicationMailer
  # @impl REPEAT_COLLABORATION.return
  def return_access(email, links)
    @links = links
    mail(to: email, subject: "Your Briofolk room links")
  end

  def invitation(engagement, token)
    @engagement, @token = engagement, token
    mail(**studio_sender(engagement.studio), to: engagement.person.email_address, subject: "Your #{engagement.role} room · #{engagement.project.studio.name}")
  end
end
