# A meeting recorded by the desktop app: one audio file per track, which the server transcribes and turns into notes.
class Recording < ApplicationRecord
  include Processable

  DEFAULT_TITLE = "Untitled meeting".freeze
  TITLE_LENGTH = 200
  NOTES_LENGTH = 50_000
  DRAFT_TRANSCRIPT_LENGTH = 500_000
  MAX_PER_USER = 10_000
  # Five hours of the desktop app's 16 kHz mono 16-bit WAV is about 576 MB.
  MAX_AUDIO_SIZE = 600.megabytes
  AUDIO_CONTENT_TYPES = %w[ audio/wav audio/x-wav audio/wave audio/vnd.wave ].freeze
  # Each audio track and the speaker its words are credited to.
  TRACKS = { microphone_audio: "You", meeting_audio: "Others" }.freeze
  STATUSES = %w[ uploaded transcribing summarizing ready failed ].freeze

  belongs_to :user
  has_one_attached :microphone_audio
  has_one_attached :meeting_audio
  has_many :transcript_segments, -> { order(:starts_at_ms, :id) }, dependent: :delete_all
  has_many :action_items, -> { order(:position) }, dependent: :delete_all

  normalizes :title, with: ->(title) { title.squish }

  attribute :title, default: DEFAULT_TITLE

  validates :title, presence: true, length: { maximum: TITLE_LENGTH }
  validates :notes, length: { maximum: NOTES_LENGTH }
  validates :draft_transcript, length: { maximum: DRAFT_TRANSCRIPT_LENGTH }
  validates :status, inclusion: { in: STATUSES }
  validate :has_audio
  validate :audio_is_wav
  validate :under_recording_limit, on: :create

  # Runs after Active Storage's own commit callback has uploaded the audio, because config.load_defaults 8.1 runs
  # after-commit callbacks in the order they're defined and has_one_attached comes first.
  after_create_commit :process_later

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def processing?
    status.in?(%w[ uploaded transcribing summarizing ])
  end

  def held_at
    started_at || created_at
  end

  def audio_tracks
    TRACKS.keys.map { |name| public_send(name) }.select(&:attached?)
  end

  private
    def has_audio
      errors.add(:base, "Attach at least one audio track: microphone_audio or meeting_audio.") if audio_tracks.empty?
    end

    def audio_is_wav
      TRACKS.each_key do |name|
        audio = public_send(name)
        next unless audio.attached?

        errors.add(name, "must be a WAV file") unless audio.blob.content_type.in?(AUDIO_CONTENT_TYPES)
        errors.add(name, "must be smaller than #{MAX_AUDIO_SIZE / 1.megabyte} MB") if audio.blob.byte_size > MAX_AUDIO_SIZE
      end
    end

    # Locks the owner's row so two uploads at once can't both squeeze in under the limit.
    def under_recording_limit
      return unless user

      User.where(id: user_id).lock.pick(:id)
      errors.add(:base, "You have #{MAX_PER_USER} recordings already. Delete some before uploading more.") if user.recordings.count >= MAX_PER_USER
    end

    def process_later
      ProcessRecordingJob.perform_later(self)
    end
end
