# A meeting recorded by the desktop app: one audio file per track, which the server transcribes and turns into notes.
class Recording < ApplicationRecord
  include Processable
  include CalendarAttendees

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
  # Five hours of speech is a few thousand segments.
  MAX_DESKTOP_SEGMENTS = 20_000
  MAX_SEGMENT_MS = 1.day.in_milliseconds
  # Notes this long are a few thousand lines.
  MAX_NOTE_LINES = 10_000
  ENHANCED_NOTES_TEXT_LENGTH = 200_000

  belongs_to :user
  has_one_attached :microphone_audio
  has_one_attached :meeting_audio
  has_many :transcript_segments, -> { order(:starts_at_ms, :id) }, dependent: :delete_all
  has_many :action_items, -> { order(:position) }, dependent: :delete_all

  normalizes :title, with: ->(title) { title.squish }
  # Anything that isn't a time becomes null, so a bad entry loses its time rather than shifting the lines after it.
  normalizes :notes_typed_at_ms, with: ->(times) { Array(times).map { |ms| Integer(ms, exception: false)&.clamp(0, MAX_SEGMENT_MS) } }

  attribute :title, default: DEFAULT_TITLE

  validates :title, presence: true, length: { maximum: TITLE_LENGTH }
  validates :notes, length: { maximum: NOTES_LENGTH }
  validates :draft_transcript, length: { maximum: DRAFT_TRANSCRIPT_LENGTH }
  validates :notes_typed_at_ms, length: { maximum: MAX_NOTE_LINES }
  validates :enhanced_notes, length: { maximum: NoteBlock::MAX_BLOCKS }
  validates :template_name, length: { maximum: NoteTemplate::NAME_LENGTH }
  validates :template_sections, length: { maximum: NoteTemplate::SECTIONS_LENGTH }
  validates :status, inclusion: { in: STATUSES }
  validates :transcribed_on, inclusion: { in: ServerSetting::TRANSCRIPTION_LOCATIONS }
  validate :has_audio, on: :create
  validate :audio_is_wav
  validate :follows_transcription_settings, on: :create
  validate :under_recording_limit, on: :create
  validate :template_is_usable, on: :create

  # Settles where a new recording is transcribed before validating, and takes the desktop app's transcript if the Mac
  # transcribed it.
  before_validation :follow_transcription_setting, on: :create
  before_validation :copy_template, on: :create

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

  def note_blocks
    enhanced_notes.map { |block| NoteBlock.load(block) }
  end

  # The enhanced notes as the plain text people edit.
  def enhanced_notes_text
    note_blocks.map(&:to_line).join("\n")
  end

  # Replaces the enhanced notes with the owner's edited text. The lines they changed become theirs.
  def edit_enhanced_notes(text)
    if text.to_s.length > ENHANCED_NOTES_TEXT_LENGTH
      errors.add(:enhanced_notes, "are too long. Keep them under #{ENHANCED_NOTES_TEXT_LENGTH.to_fs(:delimited)} characters.")
      return false
    end

    update(enhanced_notes: NoteBlock.parse(text, note_blocks).map(&:to_h), enhanced_notes_edited_at: Time.current)
  end

  # The typed notes for the notes model, each line led by the time it was written when the desktop app said, such as
  # "[12:04] pricing?".
  def timed_notes
    return notes if notes.blank?

    notes.split("\n").each_with_index.map do |line, index|
      typed_at = notes_typed_at_ms[index]
      typed_at && line.present? ? "[#{TranscriptSegment.timestamp(typed_at)}] #{line}" : line
    end.join("\n")
  end

  # The template to write the notes with: a key from NoteTemplate.for, or "" for none. Left nil, the owner's default.
  attr_accessor :template_key

  # Copies a template onto the recording, or clears it for nil.
  def template=(template)
    self.template_name = template&.name
    self.template_sections = template&.sections
  end

  # The transcript the desktop app made on the Mac, as an array of hashes with speaker, starts_at_ms, ends_at_ms and
  # text. The server keeps it only when it's set to transcribe on the desktop.
  attr_writer :desktop_transcript

  private
    def follow_transcription_setting
      @settings = ServerSetting.current
      self.transcribed_on = @settings.transcription_location
      build_desktop_transcript if transcribed_on == "desktop" && readable_desktop_transcript?
    end

    def build_desktop_transcript
      @desktop_transcript.each do |segment|
        transcript_segments.build(
          speaker: segment["speaker"],
          starts_at_ms: Integer(segment["starts_at_ms"], exception: false)&.clamp(0, MAX_SEGMENT_MS),
          ends_at_ms: Integer(segment["ends_at_ms"], exception: false)&.clamp(0, MAX_SEGMENT_MS),
          text: segment["text"].to_s.squish
        )
      end
    end

    def readable_desktop_transcript?
      @desktop_transcript.is_a?(Array) && @desktop_transcript.size <= MAX_DESKTOP_SEGMENTS && @desktop_transcript.all?(Hash)
    end

    # A server set to transcribe on the desktop needs the Mac's transcript, and turns away audio if the admin said Macs
    # shouldn't send it. The desktop app reads these settings from the API before uploading.
    def follows_transcription_settings
      return unless transcribed_on == "desktop"

      if @desktop_transcript.nil?
        errors.add(:base, "This server transcribes meetings on people's Macs. Upload them from the Goldcrest desktop app.")
      elsif !readable_desktop_transcript?
        errors.add(:base, "Send the transcript as a list of at most #{MAX_DESKTOP_SEGMENTS} segments.")
      end
      errors.add(:base, "This server doesn't accept meeting audio. Send only the transcript.") if audio_tracks.any? && !@settings.accepts_audio?
    end

    # The server transcribes from the audio. A transcript from the Mac stands in for it when Macs transcribe.
    def has_audio
      return if transcribed_on == "desktop"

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

    def copy_template
      key = template_key.nil? ? user&.default_template_key : template_key
      @template = NoteTemplate.for(user, key) if user && key.present?
      self.template = @template
    end

    # A default that no longer exists falls back to no template, but a template asked for by name has to exist.
    def template_is_usable
      errors.add(:base, "Choose a template you can use, or none.") if template_key.present? && @template.nil?
    end

    def process_later
      ProcessRecordingJob.perform_later(self)
    end
end
