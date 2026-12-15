# How apps discover the server's OAuth: the MCP endpoint's protected resource metadata (RFC 9728) names this server
# as its authorization server, whose metadata (RFC 8414) lists the endpoints.
class Oauth::MetadataController < Oauth::ApiController
  def protected_resource
    render json: { resource: mcp_url, resource_name: "Goldcrest", authorization_servers: [ issuer ],
      bearer_methods_supported: [ "header" ], scopes_supported: [ OauthGrant::SCOPE ] }
  end

  def authorization_server
    render json: {
      issuer:,
      authorization_endpoint: oauth_authorization_url,
      token_endpoint: oauth_token_url,
      registration_endpoint: oauth_registration_url,
      client_id_metadata_document_supported: true,
      revocation_endpoint: oauth_revocation_url,
      response_types_supported: [ "code" ],
      grant_types_supported: Oauth::ClientsController::GRANT_TYPES,
      code_challenge_methods_supported: [ "S256" ],
      token_endpoint_auth_methods_supported: [ "none" ],
      revocation_endpoint_auth_methods_supported: [ "none" ],
      scopes_supported: [ OauthGrant::SCOPE ],
      authorization_response_iss_parameter_supported: true
    }
  end
end
