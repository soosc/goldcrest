# Dynamic client registration (RFC 7591): an app, such as Claude, registers itself before asking anyone to approve
# it. Every app is a public client, with no secret: PKCE proves it's the app that asked.
class Oauth::ClientsController < Oauth::ApiController
  GRANT_TYPES = %w[ authorization_code refresh_token ].freeze

  rate_limit to: 30, within: 1.hour, with: -> { render_oauth_error "invalid_request", "Too many registrations. Try again later.", status: :too_many_requests }

  def create
    metadata = params.permit(:client_name, redirect_uris: [], grant_types: [], response_types: [])
    unless (Array(metadata[:grant_types]) - GRANT_TYPES).empty? && (Array(metadata[:response_types]) - [ "code" ]).empty?
      return render_oauth_error("invalid_client_metadata", "Only the authorization_code and refresh_token grants, with the code response type, are supported.")
    end

    OauthClient.prune_unused
    client = OauthClient.new(name: metadata[:client_name].presence || "An unnamed app", redirect_uris: Array(metadata[:redirect_uris]))
    if client.save
      no_store
      render status: :created, json: {
        client_id: client.client_id, client_id_issued_at: client.created_at.to_i, client_name: client.name,
        redirect_uris: client.redirect_uris, grant_types: GRANT_TYPES, response_types: [ "code" ], token_endpoint_auth_method: "none"
      }
    else
      render_oauth_error client.errors.include?(:redirect_uris) ? "invalid_redirect_uri" : "invalid_client_metadata", client.errors.full_messages.to_sentence
    end
  end
end
