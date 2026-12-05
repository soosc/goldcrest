# Transcribes a recording's audio tracks and turns the transcript into notes: a summary, decisions, action items,
# follow-ups, and enhanced notes written around what the owner typed. Running it again replaces what an earlier run made.
module Recording::Processable
  extend ActiveSupport::Concern

  SUMMARY_LENGTH = 20_000
  LIST_ITEM_LENGTH = 1_000
  MAX_LIST_ITEMS = 50

  class_methods do
    attr_writer :transcriber, :summarizer

    def transcriber
      @transcriber ||= OpenrouterTranscriber.new
    end

    def summarizer
      @summarizer ||= OpenrouterSummarizer.new
    end
  end

  # With transcribe: false, writes the notes again from the transcript the recording already has.
  def process!(transcribe: true)
    if transcribe && transcribe_here?
      update!(status: "transcribing", failure_message: nil)
      replace_transcript(transcribe_tracks)
    end
    raise Recording::ProcessingError, missing_transcript_message if transcript_segments.empty?

    update!(status: "summarizing")
    apply_notes(self.class.summarizer.summarize(title:, held_at:, notes: timed_notes, transcript: transcript_text, template: template_outline))
  end

  # Queues a failed recording again, for when the failure was something since fixed, such as a missing API key. The lock
  # makes a double click queue the job once: the second request sees the status the first one set.
  def retry_processing
    retried = with_lock do
      update!(status: "uploaded", failure_message: nil) if status == "failed"
    end
    ProcessRecordingJob.perform_later(self) if retried
    retried.present?
  end

  # Queues a finished recording to have its notes written again, from the same transcript and typed notes, with another
  # template if one is given (nil for none). It replaces any edits to the enhanced notes. The lock makes a double click
  # queue it once.
  def rewrite_notes(template: :unchanged)
    rewriting = with_lock do
      next unless status == "ready"

      self.template = template unless template == :unchanged
      update!(status: "summarizing", failure_message: nil)
    end
    ProcessRecordingJob.perform_later(self, transcribe: false) if rewriting
    rewriting.present?
  end

  def fail!(message)
    update!(status: "failed", failure_message: message.to_s.truncate(255))
  end

  def transcript_text
    labels = speaker_labels
    transcript_segments.map do |segment|
      "[#{TranscriptSegment.timestamp(segment.starts_at_ms)}] #{labels.fetch(segment.speaker, segment.speaker)}: #{segment.text}"
    end.join("\n")
  end

  private
    # The desktop app sends its own transcript when Macs transcribe. A recording the server transcribed before an admin
    # moved transcription to the desktop keeps the transcript it has: its audio doesn't go out to be transcribed again.
    def transcribe_here?
      transcribed_on == "server" && !ServerSetting.current.transcribe_on_desktop?
    end

    def missing_transcript_message
      if transcribed_on == "server" && !transcribe_here?
        "This server now transcribes meetings on people's Macs, so it won't send this recording's audio out to be transcribed."
      else
        "No speech was found in the meeting."
      end
    end

    def transcribe_tracks
      Recording::TRACKS.flat_map { |name, speaker| transcribe_track(name, speaker) }.sort_by { |segment| segment[:starts_at_ms] }
    end

    def transcribe_track(name, speaker)
      audio = public_send(name)
      return [] unless audio.attached?

      audio.open do |file|
        WavAudio.new(file).each_chunk.filter_map do |chunk|
          text = self.class.transcriber.transcribe(chunk.data).to_s.squish.truncate(TranscriptSegment::TEXT_LENGTH)
          { speaker:, starts_at_ms: chunk.starts_at_ms, ends_at_ms: chunk.ends_at_ms, text: } if text.present?
        end
      end
    rescue WavAudio::FormatError => error
      raise Recording::ProcessingError, "The #{name.to_s.humanize(capitalize: false)} #{error.message}. Upload 16-bit mono PCM WAV."
    end

    def replace_transcript(segments)
      transaction do
        transcript_segments.destroy_all
        segments.each { |segment| transcript_segments.create!(segment) }
      end
    end

    def apply_notes(notes)
      transaction do
        action_items.destroy_all
        Array(notes["action_items"]).select { |item| item.is_a?(Hash) && item["description"].present? }.first(MAX_LIST_ITEMS).each_with_index do |item, position|
          action_items.create!(
            position:,
            description: item["description"].to_s.squish.truncate(ActionItem::DESCRIPTION_LENGTH),
            owner: item["owner"].to_s.squish.truncate(ActionItem::OWNER_LENGTH).presence,
            due_on: parse_date(item["due_on"]),
            transcript_at_ms: Integer(item["transcript_at_seconds"], exception: false)&.clamp(0, 1.day.to_i)&.*(1000)
          )
        end

        update!(
          enhanced_notes: enhanced(notes["enhanced_notes"]),
          enhanced_notes_edited_at: nil,
          title: suggested_title(notes["title"]),
          summary: notes["summary"].to_s.strip.truncate(SUMMARY_LENGTH),
          decisions: list(notes["decisions"]),
          follow_ups: list(notes["follow_ups"]),
          status: "ready",
          processed_at: Time.current
        )
      end
    end

    # Keeps a title the owner gave and only replaces the placeholder.
    def suggested_title(suggestion)
      return title unless title == Recording::DEFAULT_TITLE && suggestion.to_s.squish.present?

      suggestion.to_s.squish.truncate(Recording::TITLE_LENGTH)
    end

    # The template the notes follow, for the notes model, or nil.
    def template_outline
      { name: template_name, sections: template_sections } if template_sections.present?
    end

    # Notes written around the typed ones and the template's outline. With neither there's nothing to build on, whatever
    # the model sent.
    def enhanced(blocks)
      return [] if notes.blank? && template_sections.blank?

      Array(blocks).filter_map { |block| NoteBlock.from_model(block) }.first(NoteBlock::MAX_BLOCKS).map(&:to_h)
    end

    def list(values)
      Array(values).filter_map { |value| value.to_s.squish.truncate(LIST_ITEM_LENGTH).presence }.first(MAX_LIST_ITEMS)
    end

    def parse_date(value)
      Date.iso8601(value.to_s) if value.present?
    rescue Date::Error
      nil
    end
end
