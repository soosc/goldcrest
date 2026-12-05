# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # What people said and wrote in their meetings. It's private, and a draft transcript can run to hundreds of kilobytes.
  :notes, :draft_transcript, :calendar_attendees, :attendee_names, :title,
  # Organization sign-in: the identity an admin links, and the OpenID Connect callback's state and code.
  :oidc_subject, :state, :code,
  # What MCP clients ask about, such as search terms.
  :arguments
]
