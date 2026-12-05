# The server-wide choices an admin makes on the Settings page. There's one row, made with the defaults the first time
# it's read.
class ServerSetting < ApplicationRecord
  TRANSCRIPTION_LOCATIONS = %w[ server desktop ].freeze
  RETENTION_INTERVAL = 1..3650

  validates :transcription_location, inclusion: { in: TRANSCRIPTION_LOCATIONS }
  validates :retention_days, numericality: { only_integer: true, in: RETENTION_INTERVAL }, allow_nil: true
  validate :purge_is_confirmed, if: :will_save_change_to_retention_days?

  # Ticked on the Settings page to go ahead with a retention change that deletes recordings at the next cleanup.
  attribute :purge_confirmed, :boolean, default: false

  def self.current
    create_or_find_by!(id: 1)
  end

  # The desktop app transcribes on the Mac and sends its transcript, so meeting audio never goes to OpenRouter.
  def transcribe_on_desktop?
    transcription_location == "desktop"
  end

  # How many stored recordings are older than the retention being saved, which the next cleanup deletes.
  def recordings_past_retention
    retention_days ? Recording.where(created_at: ...retention_days.days.ago).count : 0
  end

  # Whether uploads may carry meeting audio. The server needs it to transcribe; when Macs transcribe, the admin decides.
  def accepts_audio?
    !transcribe_on_desktop? || desktop_uploads_audio?
  end

  private
    # A typo such as 3 for 30 would otherwise delete months of meetings at 03:15 without a word.
    def purge_is_confirmed
      return if purge_confirmed || errors.include?(:retention_days)

      count = recordings_past_retention
      return if count.zero?

      errors.add(:base, :purge_unconfirmed, message: "Keeping recordings for #{retention_days} #{"day".pluralize(retention_days)} " \
        "deletes #{count} #{"recording".pluralize(count)} uploaded before then, at the next cleanup. Tick the box to go ahead.")
    end
end
