module Recording::CalendarAttendees
  extend ActiveSupport::Concern

  MAX_ATTENDEES = 100
  NAME_LENGTH = 200

  included do
    validate :valid_calendar_attendees
  end

  def attendee_names
    calendar_attendees.filter_map { |attendee| attendee["name"] }.uniq
  end

  # Each recording has one microphone track and one shared remote track. A two-person invite
  # can suggest a name for the remote track, but the invite can't confirm who actually spoke.
  def speaker_labels
    local, guests = calendar_attendees.partition { |attendee| attendee["current_user"] }
    return {} unless local.one?

    # "(you)" keeps the note-taker recognizable to the notes model once "You" gives way to a name.
    labels = { "You" => local.sole["name"]&.then { |name| "#{name} (you)" } }.compact
    if guests.one? && guests.sole["name"].present? && guests.sole["name"] != local.sole["name"]
      labels["Others"] = "#{guests.sole["name"]} (invited)"
    end
    labels
  end

  private
    def valid_calendar_attendees
      return if calendar_attendees.is_a?(Array) && calendar_attendees.size <= MAX_ATTENDEES &&
        calendar_attendees.all? { |attendee| valid_calendar_attendee?(attendee) }

      errors.add(:calendar_attendees, "must contain up to #{MAX_ATTENDEES} attendees with a name of up to #{NAME_LENGTH} characters or null, and a current_user boolean")
    end

    def valid_calendar_attendee?(attendee)
      return false unless attendee.is_a?(Hash) && attendee.keys.sort == %w[ current_user name ]

      valid_attendee_name?(attendee["name"]) && attendee["current_user"].in?([ true, false ])
    end

    def valid_attendee_name?(name)
      name.nil? || (name.is_a?(String) && name.size <= NAME_LENGTH && name.present? && name.exclude?("\0") && name == name.squish)
    end
end
