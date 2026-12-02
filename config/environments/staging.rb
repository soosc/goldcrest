# Staging runs exactly like production, against its own databases (config/database.yml). Deploy it with
# RAILS_ENV=staging.
require_relative "production"

Rails.application.configure do
  # Settings that have to differ from production go here, for example:
  # config.action_mailer.default_url_options = { host: "staging.example.com" }
end
