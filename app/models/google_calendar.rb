require "net/http"

# Reads a person's Google Calendar with the Calendar API, using the refresh token they granted when they connected it.
# Only the events on their primary calendar are read, with the read-only events scope.
class GoogleCalendar
  SCOPE = "https://www.googleapis.com/auth/calendar.events.readonly".freeze
  TOKEN_ENDPOINT = URI("https://oauth2.googleapis.com/token")
  EVENTS_ENDPOINT = URI("https://www.googleapis.com/calendar/v3/calendars/primary/events")
  NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNRESET, Errno::ECONNREFUSED, SocketError, OpenSSL::SSL::SSLError, EOFError ].freeze
  MAX_EVENTS = 250

  # Google couldn't answer, or answered with something unexpected. Worth trying again later.
  class Error < StandardError; end
  # The person revoked access, or Google expired the grant. They need to connect again.
  class Revoked < Error; end
  # Google turned down an access token before it was due to expire. A new one may work.
  class ExpiredToken < Error; end

  def initialize(client_id: Rails.configuration.x.google_client_id, client_secret: Rails.configuration.x.google_client_secret)
    @client_id = client_id
    @client_secret = client_secret
  end

  # A new access token for a refresh token, with how many seconds it lasts.
  def refresh(refresh_token)
    request = Net::HTTP::Post.new(TOKEN_ENDPOINT)
    request.set_form_data(client_id: @client_id, client_secret: @client_secret, refresh_token:, grant_type: "refresh_token")
    response = deliver(request)
    answer = parse(response)
    raise Revoked, "Google no longer lets Goldcrest read this calendar." if response.code == "400" && answer["error"] == "invalid_grant"
    raise Error, "Google wouldn't renew calendar access (HTTP #{response.code})." unless response.is_a?(Net::HTTPSuccess) && answer["access_token"].present?

    answer.slice("access_token", "expires_in")
  end

  # The events overlapping from...to, as Google's event resources, recurring events expanded, in start order.
  def events(access_token, from:, to:)
    uri = EVENTS_ENDPOINT.dup
    uri.query = URI.encode_www_form(timeMin: from.iso8601, timeMax: to.iso8601, singleEvents: true, orderBy: "startTime", maxResults: MAX_EVENTS)
    request = Net::HTTP::Get.new(uri)
    request["Authorization"] = "Bearer #{access_token}"
    response = deliver(request)
    raise ExpiredToken, "Google turned down the calendar access token." if response.code == "401"
    raise Error, "Google Calendar couldn't answer (HTTP #{response.code})." unless response.is_a?(Net::HTTPSuccess)

    Array(parse(response)["items"])
  end

  private
    # Tests replace this, so they never reach the network.
    def deliver(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) { |http| http.request(request) }
    rescue *NETWORK_ERRORS => error
      raise Error, "Couldn't reach Google (#{error.class.name.demodulize})."
    end

    def parse(response)
      answer = JSON.parse(response.body.to_s)
      answer.is_a?(Hash) ? answer : {}
    rescue JSON::ParserError
      {}
    end
end
