class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAIL_FROM", "studio@localhost")
  layout "mailer"

  def studio_sender(studio)
    address = Mail::Address.new(ENV.fetch("MAIL_FROM", "studio@localhost")).address
    { from: email_address_with_name(address, "#{studio.name} via Briofolk"), reply_to: studio.reply_address }
  end
end
