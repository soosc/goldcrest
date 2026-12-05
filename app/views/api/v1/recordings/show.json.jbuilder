json.recording do
  json.partial! "api/v1/recordings/recording", recording: @recording
  json.template_name @recording.template_name
  json.notes @recording.notes
  json.enhanced_notes @recording.note_blocks do |block|
    json.style block.style
    json.depth block.depth
    json.text block.text
    json.from_notes block.from_notes
    json.transcript_at_ms block.transcript_at_ms
  end
  json.enhanced_notes_edited_at @recording.enhanced_notes_edited_at
  json.summary @recording.summary
  json.decisions @recording.decisions
  json.follow_ups @recording.follow_ups
  json.calendar_attendees @recording.attendee_names
  json.action_items @recording.action_items do |item|
    json.description item.description
    json.owner item.owner
    json.due_on item.due_on
    json.transcript_at_ms item.transcript_at_ms
    json.completed_at item.completed_at
  end
  labels = @recording.speaker_labels
  json.transcript @recording.transcript_segments do |segment|
    json.speaker segment.speaker
    json.speaker_label labels.fetch(segment.speaker, segment.speaker)
    json.starts_at_ms segment.starts_at_ms
    json.ends_at_ms segment.ends_at_ms
    json.text segment.text
  end
end
