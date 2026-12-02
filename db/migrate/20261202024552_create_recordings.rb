class CreateRecordings < ActiveRecord::Migration[8.1]
  def change
    create_table :recordings do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :title, null: false
      t.datetime :started_at
      t.string :status, null: false, default: "uploaded"
      t.text :notes
      t.text :draft_transcript
      t.text :summary
      t.jsonb :decisions, null: false, default: []
      t.jsonb :follow_ups, null: false, default: []
      t.string :failure_message
      t.datetime :processed_at

      t.timestamps
    end
    add_index :recordings, [ :user_id, :created_at ]

    create_table :transcript_segments do |t|
      t.references :recording, null: false, foreign_key: true, index: false
      t.string :speaker, null: false
      t.integer :starts_at_ms, null: false
      t.integer :ends_at_ms, null: false
      t.text :text, null: false

      t.timestamps
    end
    add_index :transcript_segments, [ :recording_id, :starts_at_ms ]

    create_table :action_items do |t|
      t.references :recording, null: false, foreign_key: true, index: false
      t.integer :position, null: false
      t.string :description, null: false
      t.string :owner
      t.date :due_on
      t.integer :transcript_at_ms
      t.datetime :completed_at

      t.timestamps
    end
    add_index :action_items, [ :recording_id, :position ], unique: true
  end
end
