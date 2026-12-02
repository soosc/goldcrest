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
end
