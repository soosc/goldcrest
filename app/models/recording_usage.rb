# Counts retained recordings without retrieving owners or meeting content.
class RecordingUsage
  DAYS = 30

  attr_reader :days, :uploads_by_status, :active_recorders, :uploads_by_location

  def initialize(now: Time.current)
    today = now.utc.to_date
    first_day = today - (DAYS - 1)
    midnight = Time.utc(first_day.year, first_day.month, first_day.day)
    records = Recording.where(created_at: midnight..now)
    @uploads_by_status = records.group(:status).count
    @active_recorders = records.distinct.count(:user_id)
    @uploads_by_location = records.group(:transcribed_on).count
    grouped = records.group(Arel.sql("DATE(recordings.created_at)")).count
    @days = (first_day..today).to_a.reverse.index_with { |day| grouped.fetch(day, 0) }
  end

  def uploads
    uploads_by_status.values.sum
  end
end
