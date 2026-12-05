# The server-wide choices an admin makes on the Settings page. There's one row, made with the defaults the first time
# it's read.
class ServerSetting < ApplicationRecord
  TRANSCRIPTION_LOCATIONS = %w[ server desktop ].freeze
  RETENTION_INTERVAL = 1..3650

  validates :transcription_location, inclusion: { in: TRANSCRIPTION_LOCATIONS }
  validates :retention_days, numericality: { only_integer: true, in: RETENTION_INTERVAL }, allow_nil: true

  def self.current
    create_or_find_by!(id: 1)
  end

  # The desktop app transcribes on the Mac and sends its transcript, so meeting audio never goes to OpenRouter.
  def transcribe_on_desktop?
    transcription_location == "desktop"
  end

  # Whether uploads may carry meeting audio. The server needs it to transcribe; when Macs transcribe, the admin decides.
  def accepts_audio?
    !transcribe_on_desktop? || desktop_uploads_audio?
  end
end
