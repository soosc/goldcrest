# What the OAuth endpoints apps call directly have in common: browser-based apps, such as MCP inspectors, may call them
# from other sites, since they take no cookies; their answers are never cached; and errors follow RFC 6749.
class Oauth::ApiController < ActionController::API
  before_action :allow_other_sites

  # A browser asking whether another site may call this.
  def preflight
    head :no_content
  end

  private
    def allow_other_sites
      headers["Access-Control-Allow-Origin"] = "*"
      headers["Access-Control-Allow-Methods"] = "GET, POST, OPTIONS"
      headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type, MCP-Protocol-Version"
      headers["Access-Control-Max-Age"] = "86400"
    end

    def no_store
      headers["Cache-Control"] = "no-store"
      headers["Pragma"] = "no-cache"
    end

    def render_oauth_error(error, description, status: :bad_request)
      no_store
      render json: { error:, error_description: description }, status:
    end

    def issuer
      request.base_url
    end

    # The addresses an app may name as the resource its tokens are for: the MCP endpoint, or the server itself.
    def resources
      [ mcp_url, issuer ]
    end

    # Apps without a secret send client_id as a parameter. Some send it as HTTP Basic's user name instead.
    def client
      client_id = params[:client_id].presence
      client_id ||= ActionController::HttpAuthentication::Basic.user_name_and_password(request).first if request.authorization.to_s.start_with?("Basic ")
      OauthClient.find_by(client_id: client_id.to_s) if client_id.present?
    end
end
