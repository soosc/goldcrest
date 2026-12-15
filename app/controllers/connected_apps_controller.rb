# Disconnects an app, such as Claude, that someone approved to read their meetings: its tokens stop working at once.
class ConnectedAppsController < ApplicationController
  def destroy
    grant = Current.user.oauth_grants.find(params.expect(:id))
    grant.destroy!
    redirect_to api_tokens_path, notice: "Disconnected #{grant.oauth_client.name}.", status: :see_other
  end
end
