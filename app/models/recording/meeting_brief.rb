# Context comes from this person's own finished recordings. Calendar display names can match
# several people, so the brief shows the underlying meetings and leaves interpretation to the reader.
class Recording::MeetingBrief
  include ActiveModel::Model

  LIMIT = 5
  HELD_AT = Arel.sql("COALESCE(recordings.started_at, recordings.created_at)")

  attr_accessor :user, :title, :attendee_names

  validate :valid_title
  validate :valid_attendee_names

  def meetings
    now = Time.current
    records = user.recordings.where(status: "ready").where(HELD_AT.between((now - 90.days)...now))
    related_records(records).order(HELD_AT.desc, id: :desc).limit(LIMIT).includes(:action_items).map do |recording|
      {
        id: recording.id,
        title: recording.title,
        held_at: recording.held_at,
        summary: recording.summary.to_s.squish.truncate(500),
        open_actions: recording.action_items.reject(&:completed_at?).first(3).map do |action|
          { description: action.description.truncate(240), owner: action.owner, due_on: action.due_on }
        end
      }
    end
  end

  private
    def related_records(records)
      names = attendee_names.map { |name| name.squish.downcase }.reject(&:empty?).uniq
      return records.where("LOWER(recordings.title) = ?", title.squish.downcase) if names.empty?

      records.where(<<~SQL.squish, names)
        EXISTS (
          SELECT 1 FROM jsonb_array_elements(recordings.calendar_attendees) AS attendee
          WHERE attendee->>'current_user' = 'false' AND LOWER(attendee->>'name') IN (?)
        )
      SQL
    end

    def valid_attendee_names
      return if attendee_names.is_a?(Array) && attendee_names.size <= Recording::CalendarAttendees::MAX_ATTENDEES &&
        attendee_names.all? { |name| name.is_a?(String) && name.size <= Recording::CalendarAttendees::NAME_LENGTH && name.exclude?("\0") }

      errors.add(:attendee_names, "must be a list of calendar display names")
    end

    def valid_title
      return if title.is_a?(String) && title.size <= Recording::TITLE_LENGTH && title.exclude?("\0") && title.squish.present?

      errors.add(:title, "must be a meeting title of up to #{Recording::TITLE_LENGTH} characters")
    end
end
