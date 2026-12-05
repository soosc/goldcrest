module RecordingsHelper
  # "Priya · due December 5, 2026 · at 12:04", leaving out whatever the notes didn't say.
  def action_item_details(item)
    details = [
      item.owner,
      ("due #{l(item.due_on, format: :long)}" if item.due_on),
      ("at #{TranscriptSegment.timestamp(item.transcript_at_ms)}" if item.transcript_at_ms)
    ]
    safe_join(details.compact, " · ")
  end

  # One block of the enhanced notes. The owner's own words and the model's additions look different, and each addition
  # links to the transcript lines it draws on. segments is the transcript, in time order.
  def note_block(block, segments)
    classes = [ "note", "note-#{block.style}", "note-depth-#{block.depth}", ("note-added" unless block.from_notes) ]
    content_tag(block.style == "heading" ? :h3 : :p, class: classes) do
      safe_join([ block.text, *note_citations(block, segments) ], " ")
    end
  end

  private
    def note_citations(block, segments)
      block.transcript_at_ms.filter_map do |ms|
        segment = segment_at(ms, segments)
        link_to TranscriptSegment.timestamp(ms), "##{dom_id(segment)}", class: "citation" if segment
      end
    end

    # The segment being spoken at ms: the last one that starts at or before it.
    def segment_at(ms, segments)
      after = segments.bsearch_index { |segment| segment.starts_at_ms > ms }
      return segments.last if after.nil?

      segments[after - 1] if after.positive?
    end
end
