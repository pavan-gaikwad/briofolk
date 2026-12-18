# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :address, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc, :body, :brief, :terms, :session_details, :statement, :agreed_amount, :links, :files, :amount, :reference, :change_note, :money_note, :reason, :details
]

# @impl GUEST_COLLABORATION.access
# Keep guest correspondence and agreement content out of request/database logs.

# @impl MONEY_TRACKING.lines
