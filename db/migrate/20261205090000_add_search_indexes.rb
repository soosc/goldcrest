# Full-text indexes for Recording::Search. They index expressions rather than new columns, so existing tables aren't
# rewritten, and they're built concurrently so uploads carry on while they build. The expressions must stay exactly
# as Recording::Search writes them, or Postgres won't use the indexes.
class AddSearchIndexes < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :transcript_segments, "to_tsvector('english'::regconfig, text)",
      using: :gin, name: "index_transcript_segments_on_search", algorithm: :concurrently
    add_index :recordings, <<~SQL.squish, using: :gin, name: "index_recordings_on_search", algorithm: :concurrently
      (setweight(to_tsvector('english'::regconfig, (title)::text), 'A') ||
        setweight(to_tsvector('english'::regconfig, COALESCE(summary, '')), 'B') ||
        setweight(to_tsvector('english'::regconfig, COALESCE(notes, '')), 'B') ||
        setweight(to_tsvector('english'::regconfig, jsonb_path_query_array(enhanced_notes, '$[*].text')), 'B') ||
        setweight(to_tsvector('english'::regconfig, (decisions || follow_ups)), 'C'))
    SQL
  end
end
