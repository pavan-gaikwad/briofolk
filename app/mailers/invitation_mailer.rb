# @impl STUDIO_FOUNDATION.invites
class InvitationMailer < ApplicationMailer
  def invite(invitation, token)
    @invitation = invitation
    @url = invitation_url(token: token)
    mail **studio_sender(invitation.studio), to: invitation.email_address, subject: "Join #{invitation.studio.name} on Briofolk"
  end
end
