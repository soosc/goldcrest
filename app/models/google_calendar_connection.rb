# A person's Google Calendar, connected from the Calendar page. The desktop app reads its events through the API, so
# meetings on Google Calendar get their titles and attendees even when the Mac's Calendar app doesn't have them.
class GoogleCalendarConnection < ApplicationRecord
  # Renew the access token this long before Google says it expires.
  EXPIRY_MARGIN = 1.minute
  AGENDA_LENGTH = 5_000
  TITLE_LENGTH = 500
  MAX_ATTENDEES = 100

  Event = Data.define(:id, :title, :starts_at, :ends_at, :agenda, :attendees)
  Attendee = Data.define(:name, :current_user)

  belongs_to :user

  encrypts :refresh_token, :access_token

  validates :email, presence: true, length: { maximum: 320 }
  validates :refresh_token, presence: true

  class << self
    attr_writer :client

    def client
      @client ||= GoogleCalendar.new
    end
  end

  # The timed events overlapping from...to that the person hasn't declined. An access token Google turns down is
  # renewed once. A revoked grant removes the connection and raises GoogleCalendar::Revoked.
  def events(from:, to:)
    items = begin
      self.class.client.events(current_access_token, from:, to:)
    rescue GoogleCalendar::ExpiredToken
      update!(access_token: nil, access_token_expires_at: nil)
      self.class.client.events(current_access_token, from:, to:)
    end
    items.filter_map { |item| event_from(item) }
  rescue GoogleCalendar::Revoked
    destroy!
    raise
  end

  private
    def current_access_token
      return access_token if access_token.present? && access_token_expires_at&.future?

      token = self.class.client.refresh(refresh_token)
      update!(access_token: token["access_token"], access_token_expires_at: Integer(token["expires_in"], exception: false).to_i.seconds.from_now - EXPIRY_MARGIN)
      access_token
    end

    # Like the Mac's calendar: no all-day or cancelled events, nor ones the person declined.
    def event_from(item)
      title = item["summary"].to_s.squish.first(TITLE_LENGTH)
      starts_at, ends_at = %w[ start end ].map { Time.iso8601(item.dig(it, "dateTime").to_s) }
      return if title.empty? || item["status"] == "cancelled" || Array(item["attendees"]).any? { it["self"] && it["responseStatus"] == "declined" }

      Event.new(id: item["id"].to_s, title:, starts_at:, ends_at:, agenda: agenda(item["description"]), attendees: attendees(item))
    rescue ArgumentError # All-day events have a date instead of a time.
      nil
    end

    # Everyone invited and the organizer, without rooms or people who declined, named only where Google has a name.
    def attendees(item)
      people = Array(item["attendees"])
      organizer = item["organizer"]
      people += [ organizer ] if organizer && people.none? { same_person?(it, organizer) }
      people.reject { it["resource"] || it["responseStatus"] == "declined" }.uniq { it["email"].to_s.downcase.presence || it.object_id }
        .first(MAX_ATTENDEES).map { Attendee.new(name: display_name(it), current_user: it["self"] == true) }
    end

    def same_person?(one, other)
      one["email"].present? && one["email"].casecmp?(other["email"].to_s)
    end

    def display_name(person)
      name = person["displayName"].to_s.squish
      name unless name.empty? || name.include?("@")
    end

    # Google keeps descriptions as HTML.
    def agenda(description)
      text = ActionController::Base.helpers.strip_tags(description.to_s.gsub(%r{<br\s*/?>|</(p|li|div|h[1-6])>}i, "\n")).gsub(/[ \t]+/, " ").strip
      CGI.unescapeHTML(text).first(AGENDA_LENGTH).presence
    end
end
