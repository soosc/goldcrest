# What Google sends back, through OmniAuth, when someone connects their calendar: whether Goldcrest can use it, and
# what to keep from it.
class GoogleCalendarConnection::Grant
  def initialize(auth, domain: Rails.configuration.x.google_workspace_domain)
    @auth = auth || {}
    @domain = domain
  end

  # Why the grant can't be used, or nil when it can.
  def problem
    if !verified? then "Google didn’t confirm that account. Try again."
    elsif !in_domain? then "Connect your #{@domain} Google Workspace account."
    elsif !calendar_scope? then "Allow Goldcrest to see your calendar events, then try again."
    elsif refresh_token.blank? then "Google didn’t grant lasting access. Try again."
    end
  end

  def attributes
    { email: info["email"], refresh_token:, access_token: credentials["token"],
      access_token_expires_at: credentials["expires_in"].to_i.seconds.from_now - GoogleCalendarConnection::EXPIRY_MARGIN }
  end

  private
    def verified?
      @auth["provider"] == "google" && info["email"].present? && info["email_verified"].to_s == "true"
    end

    def in_domain?
      @domain.nil? || info["hd"].to_s.downcase == @domain
    end

    # People can untick the calendar box on Google's consent page. Google lists the scopes granted.
    def calendar_scope?
      scopes = credentials["scope"].to_s.split
      scopes.empty? || scopes.include?(GoogleCalendar::SCOPE)
    end

    def refresh_token
      credentials["refresh_token"]
    end

    # The ID token's claims and user info, which the middleware verified.
    def info
      @auth.dig("extra", "raw_info") || {}
    end

    def credentials
      @auth["credentials"] || {}
    end
end
