# Searches one person's meetings: their titles, summaries, decisions, follow-ups, written-up notes, typed notes and
# transcripts. It's what MCP clients use to answer questions about past meetings, so each result says where it matched:
# the note lines and the transcript passages, with the moment and a link to it.
#
# Queries use Postgres full-text search in web-search syntax: words in any order ("pricing tier"), "quoted phrases",
# OR, and -word to leave one out. Words are stemmed, so "priced" finds "pricing". A query with no searchable words,
# such as "100%", is matched as a phrase instead.
class Recording::Search
  QUERY_LENGTH = 200
  MAX_PASSAGES = 3
  MAX_NOTE_LINES = 3
  # The lines either side of a transcript match that come with it, so the reader sees the exchange.
  CONTEXT_MS = 20_000
  MAX_CONTEXT_LINES = 7
  HEADLINE_OPTIONS = "StartSel=**, StopSel=**, MaxWords=30, MinWords=12, MaxFragments=2, FragmentDelimiter=\" … \"".freeze
  # These must match the expressions db/migrate/20261205090000_add_search_indexes.rb indexes.
  SEGMENT_DOCUMENT = "to_tsvector('english'::regconfig, transcript_segments.text)".freeze
  RECORDING_DOCUMENT = <<~SQL.squish.freeze
    (setweight(to_tsvector('english'::regconfig, (recordings.title)::text), 'A') ||
      setweight(to_tsvector('english'::regconfig, COALESCE(recordings.summary, '')), 'B') ||
      setweight(to_tsvector('english'::regconfig, COALESCE(recordings.notes, '')), 'B') ||
      setweight(to_tsvector('english'::regconfig, jsonb_path_query_array(recordings.enhanced_notes, '$[*].text')), 'B') ||
      setweight(to_tsvector('english'::regconfig, (recordings.decisions || recordings.follow_ups)), 'C'))
  SQL

  Result = Data.define(:recording, :matches)

  # recordings is the person's own recordings, already narrowed by date if asked: every query starts from it.
  def initialize(recordings, query)
    @recordings = recordings
    @query = query.to_s.squish.first(QUERY_LENGTH)
  end

  # The best matches first, then the newest. Each result's matches list the notes and transcript passages that matched.
  def results(limit:)
    return [] if @query.empty?

    words? ? ranked(limit) : phrase(limit)
  end

  private
    def words?
      Recording.connection.select_value(Recording.sanitize_sql_array([ "SELECT numnode(websearch_to_tsquery('english'::regconfig, ?)) > 0", @query ]))
    end

    # The one place the query enters SQL: as a tsquery named query, which every other fragment refers to.
    def query_join
      Recording.sanitize_sql_array([ "CROSS JOIN websearch_to_tsquery('english'::regconfig, ?) AS query", @query ])
    end

    def ranked(limit)
      scores = Hash.new(0.0)
      @recordings.joins(query_join).where("#{RECORDING_DOCUMENT} @@ query")
        .pluck(:id, Arel.sql("ts_rank_cd(#{RECORDING_DOCUMENT}, query)"))
        .each { |id, rank| scores[id] += 2 * rank }
      TranscriptSegment.joins(:recording).merge(@recordings.unscope(:order, :limit)).joins(query_join)
        .where("#{SEGMENT_DOCUMENT} @@ query").group(:recording_id)
        .pluck(:recording_id, Arel.sql("MAX(ts_rank_cd(#{SEGMENT_DOCUMENT}, query))"))
        .each { |id, rank| scores[id] += rank }

      recordings = Recording.where(id: scores.keys).index_by(&:id)
      scores.keys.sort_by { |id| [ -scores[id], -recordings[id].held_at.to_f ] }.first(limit)
        .map { |id| Result.new(recordings[id], note_matches(recordings[id]) + passages(recordings[id])) }
    end

    # Notes fields that matched, highlighted, then the written-up note lines that matched, with what they cite.
    def note_matches(recording)
      fields = {
        "title" => "recordings.title", "summary" => "recordings.summary", "typed notes" => "recordings.notes",
        "decisions and follow-ups" => "array_to_string(ARRAY(SELECT jsonb_array_elements_text(recordings.decisions || recordings.follow_ups)), ' / ')"
      }
      columns = fields.values.flat_map do |text|
        [ "to_tsvector('english'::regconfig, COALESCE(#{text}, '')) @@ query",
          "ts_headline('english'::regconfig, COALESCE(#{text}, ''), query, '#{HEADLINE_OPTIONS}')" ]
      end
      values = Recording.where(id: recording.id).joins(query_join).pick(*columns.map { Arel.sql(it) })
      highlights = fields.keys.zip(values.each_slice(2)).filter_map { |field, (matched, text)| { field:, text: } if matched }
      highlights + note_lines(recording)
    end

    def note_lines(recording)
      Recording.where(id: recording.id).joins(query_join).joins("CROSS JOIN jsonb_array_elements(recordings.enhanced_notes) AS block")
        .where("to_tsvector('english'::regconfig, COALESCE(block->>'text', '')) @@ query").limit(MAX_NOTE_LINES)
        .pluck(Arel.sql("block->>'text'"), Arel.sql("block->'transcript_at_ms'")).map do |text, cites|
          cites = JSON.parse(cites) if cites.is_a?(String)
          { field: "notes", text:, cites: Array(cites).grep(Integer).map { |ms| TranscriptSegment.timestamp(ms) } }
        end
    end

    # The best-matching transcript lines, each with the lines around it, skipping matches already inside a passage.
    def passages(recording)
      labels = recording.speaker_labels
      hits = recording.transcript_segments.joins(query_join).where("#{SEGMENT_DOCUMENT} @@ query")
        .reorder(Arel.sql("ts_rank_cd(#{SEGMENT_DOCUMENT}, query) DESC"), :starts_at_ms).limit(MAX_PASSAGES * 4)
      windows = []
      hits.each_with_object([]) do |hit, passages|
        break passages if passages.size >= MAX_PASSAGES
        next if windows.any? { it.cover?(hit.starts_at_ms) }

        window = (hit.starts_at_ms - CONTEXT_MS)..(hit.starts_at_ms + CONTEXT_MS)
        windows << window
        context = recording.transcript_segments.where(starts_at_ms: window).limit(MAX_CONTEXT_LINES)
        passages << { field: "transcript", at: TranscriptSegment.timestamp(hit.starts_at_ms), segment: hit,
          speaker: labels.fetch(hit.speaker, hit.speaker), text: hit.text,
          context: context.map { |line| "[#{TranscriptSegment.timestamp(line.starts_at_ms)}] #{labels.fetch(line.speaker, line.speaker)}: #{line.text}" } }
      end
    end

    # For queries with no searchable words: the meetings containing the text as typed, ignoring case, newest first.
    def phrase(limit)
      pattern = "%#{Recording.sanitize_sql_like(@query)}%"
      @recordings.newest_first.limit(limit).where(<<~SQL.squish, pattern:).map { |recording| Result.new(recording, phrase_matches(recording, pattern)) }
        recordings.title ILIKE :pattern OR recordings.summary ILIKE :pattern OR recordings.notes ILIKE :pattern
          OR EXISTS (SELECT 1 FROM transcript_segments WHERE transcript_segments.recording_id = recordings.id AND transcript_segments.text ILIKE :pattern)
      SQL
    end

    def phrase_matches(recording, pattern)
      found = { "title" => recording.title, "summary" => recording.summary, "typed notes" => recording.notes }
        .select { |_field, text| text.to_s.downcase.include?(@query.downcase) }
        .map { |field, text| { field:, text: excerpt(text) } }
      segment = recording.transcript_segments.where("text ILIKE ?", pattern).first
      found << { field: "transcript", at: TranscriptSegment.timestamp(segment.starts_at_ms), segment:, text: excerpt(segment.text) } if segment
      found
    end

    def excerpt(text, radius = 100)
      at = text.downcase.index(@query.downcase).to_i
      start = [ at - radius, 0 ].max
      finish = at + @query.length + radius
      [ ("…" if start.positive?), text[start...finish].squish, ("…" if finish < text.length) ].join
    end
end
