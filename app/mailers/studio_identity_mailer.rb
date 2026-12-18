class StudioIdentityMailer < ApplicationMailer
  def verification(identity, token)
    @identity = identity
    @url = studio_identity_url(identity.studio, kind: identity.owner.is_a?(Studio) ? "studio" : "personal", token: token)
    mail to: identity.address, subject: "Verify your email for #{identity.studio.name}"
  end
end
