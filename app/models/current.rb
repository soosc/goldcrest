class Current < ActiveSupport::CurrentAttributes
  # A browser signs in with a session; a machine client, such as the desktop recorder, with an API token.
  attribute :session, :api_token

  def user
    (session || api_token)&.user
  end
end
