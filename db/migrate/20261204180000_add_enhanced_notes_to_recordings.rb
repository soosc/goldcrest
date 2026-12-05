class AddEnhancedNotesToRecordings < ActiveRecord::Migration[8.1]
  def change
    # When each line of the typed notes was written, in milliseconds into the meeting, one entry per line (null when
    # the time isn't known).
    add_column :recordings, :notes_typed_at_ms, :jsonb, default: [], null: false
    # The notes the model writes around the typed ones: an array of blocks, each saying whether its text came from the
    # person or the model, and which moments of the transcript it draws on.
    add_column :recordings, :enhanced_notes, :jsonb, default: [], null: false
    add_column :recordings, :enhanced_notes_edited_at, :datetime
  end
end
