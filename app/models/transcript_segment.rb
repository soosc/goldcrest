class TranscriptSegment < ApplicationRecord
  TEXT_LENGTH = 10_000

  belongs_to :recording

  validates :speaker, inclusion: { in: Recording::TRACKS.values }
  validates :text, presence: true, length: { maximum: TEXT_LENGTH }
  validates :starts_at_ms, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :ends_at_ms, numericality: { only_integer: true, greater_than_or_equal_to: :starts_at_ms }, if: :starts_at_ms

  # 75_000 ms reads as "01:15", and anything past an hour as "1:01:15".
  def self.timestamp(ms)
    hours, rest = ms.to_i.div(1000).divmod(3600)
    minutes, seconds = rest.divmod(60)
    hours.positive? ? format("%d:%02d:%02d", hours, minutes, seconds) : format("%02d:%02d", minutes, seconds)
  end
end
