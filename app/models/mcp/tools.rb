# The read-only tools the MCP server offers over one user's meetings. Every query starts from the user's own
# recordings. A tool that runs but finds nothing useful, such as a meeting that isn't theirs, answers with isError, as
# MCP asks; bad arguments are a JSON-RPC error.
class Mcp::Tools
  DEFAULT_LIMIT = 20
  SEARCH_LIMIT = 10
  MAX_LIMIT = 50
  MAX_ACTION_ITEMS = 200
  QUERY_LENGTH = 200
  # Enough for a few hours of meeting without flooding the model's context.
  MAX_TRANSCRIPT_SEGMENTS = 5_000
  # get_transcript's page of lines, about half an hour of conversation.
  TRANSCRIPT_PAGE = 400

  READ_ONLY = { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false }.freeze
  LIMIT = { type: "integer", minimum: 1, maximum: MAX_LIMIT, description: "How many to return, newest first. Defaults to #{DEFAULT_LIMIT}." }.freeze

  DEFINITIONS = [
    {
      name: "list_meetings",
      title: "List meetings",
      description: "Lists the user's meetings, newest first, with their dates and status. Narrow it to a date range with after and before.",
      inputSchema: {
        type: "object",
        properties: {
          after: { type: "string", format: "date", description: "Only meetings on or after this date, as YYYY-MM-DD." },
          before: { type: "string", format: "date", description: "Only meetings before this date, as YYYY-MM-DD." },
          limit: LIMIT
        },
        additionalProperties: false
      },
      annotations: READ_ONLY
    },
    {
      name: "search_meetings",
      title: "Search meetings",
      description: "Searches the user's meetings: titles, summaries, decisions, follow-ups, written-up notes, typed notes and transcripts. " \
        "Best matches first. Each meeting lists what matched: highlighted notes (**like this**), note lines with the transcript moments they cite, " \
        "and transcript passages with the lines around them and a url to that moment. Search again with other words if the first try misses.",
      inputSchema: {
        type: "object",
        properties: {
          query: { type: "string", minLength: 1, maxLength: Recording::Search::QUERY_LENGTH,
            description: "Words to find, in any order and any form (\"priced\" finds \"pricing\"). Use \"quotes\" for a phrase, OR for either word, and -word to leave one out." },
          after: { type: "string", format: "date", description: "Only meetings on or after this date, as YYYY-MM-DD." },
          before: { type: "string", format: "date", description: "Only meetings before this date, as YYYY-MM-DD." },
          limit: { type: "integer", minimum: 1, maximum: MAX_LIMIT, description: "How many meetings to return. Defaults to #{SEARCH_LIMIT}." }
        },
        required: %w[ query ],
        additionalProperties: false
      },
      annotations: READ_ONLY
    },
    {
      name: "get_meeting",
      title: "Get a meeting",
      description: "Returns one of the user's meetings: its summary, decisions, action items, follow-ups, the notes written around what the user typed, what they typed, and its transcript if asked for.",
      inputSchema: {
        type: "object",
        properties: {
          id: { type: "integer", description: "The meeting's id, from list_meetings or search_meetings." },
          include_transcript: { type: "boolean", description: "Also return the whole transcript, which can be long. Defaults to false. To read part of it, use get_transcript." }
        },
        required: %w[ id ],
        additionalProperties: false
      },
      annotations: READ_ONLY
    },
    {
      name: "get_transcript",
      title: "Read a transcript",
      description: "Returns part of one meeting's transcript, each line with its time and speaker, such as the minutes around a passage search_meetings found. " \
        "Returns up to #{TRANSCRIPT_PAGE} lines; next_from says where to carry on.",
      inputSchema: {
        type: "object",
        properties: {
          id: { type: "integer", description: "The meeting's id." },
          from: { type: "string", description: "Where to start, as a time into the meeting like 12:04 or 1:02:30. Defaults to the start." },
          to: { type: "string", description: "Where to stop, as a time into the meeting. Defaults to the end." }
        },
        required: %w[ id ],
        additionalProperties: false
      },
      annotations: READ_ONLY
    },
    {
      name: "list_action_items",
      title: "List action items",
      description: "Lists action items from the user's meetings, newest meeting first, with who owns each and when it's due.",
      inputSchema: {
        type: "object",
        properties: {
          status: { type: "string", enum: %w[ open done all ], description: "open (the default), done or all." },
          owner: { type: "string", maxLength: QUERY_LENGTH, description: "Only items whose owner contains this name, ignoring case." },
          limit: { type: "integer", minimum: 1, maximum: MAX_ACTION_ITEMS, description: "How many to return. Defaults to 50." }
        },
        additionalProperties: false
      },
      annotations: READ_ONLY
    }
  ].freeze

  def initialize(user:, recording_url:)
    @user = user
    @recording_url = recording_url
  end

  # Runs a tool and returns MCP's tool result: the answer as JSON text, and as structured content.
  def call(name, arguments)
    answer =
      case name
      when "list_meetings" then list_meetings(arguments)
      when "search_meetings" then search_meetings(arguments)
      when "get_meeting" then get_meeting(arguments)
      when "get_transcript" then get_transcript(arguments)
      when "list_action_items" then list_action_items(arguments)
      else raise Mcp::Server::Error.new(Mcp::Server::INVALID_PARAMS, "Unknown tool: #{name.to_s.truncate(100)}")
      end
    { content: [ { type: "text", text: JSON.pretty_generate(answer) } ], structuredContent: answer }
  rescue ActiveRecord::RecordNotFound
    { content: [ { type: "text", text: "No meeting with that id. Use list_meetings or search_meetings to find one." } ], isError: true }
  end

  private
    def list_meetings(arguments)
      { meetings: dated(@user.recordings.newest_first.limit(limit(arguments)), arguments).map { |recording| meeting_summary(recording) } }
    end

    def dated(recordings, arguments)
      recordings = recordings.where("COALESCE(started_at, recordings.created_at) >= ?", date(arguments, "after")) if arguments["after"].present?
      recordings = recordings.where("COALESCE(started_at, recordings.created_at) < ?", date(arguments, "before")) if arguments["before"].present?
      recordings
    end

    def search_meetings(arguments)
      query = arguments["query"].to_s.squish
      raise invalid("query must be between 1 and #{Recording::Search::QUERY_LENGTH} characters.") unless query.length.between?(1, Recording::Search::QUERY_LENGTH)

      limit = Integer(arguments["limit"], exception: false)&.clamp(1, MAX_LIMIT) || SEARCH_LIMIT
      results = Recording::Search.new(dated(@user.recordings, arguments), query).results(limit:)
      { meetings: results.map { |result| meeting_summary(result.recording).merge(matches: result.matches.map { |match| linked(result.recording, match) }) } }
    end

    def get_meeting(arguments)
      id = Integer(arguments["id"], exception: false)
      raise invalid("id must be a meeting's id.") unless id

      recording = @user.recordings.find(id)
      meeting = meeting_summary(recording).merge(
        failure_message: recording.failure_message,
        summary: recording.summary,
        decisions: recording.decisions,
        follow_ups: recording.follow_ups,
        action_items: recording.action_items.map { |item| action_item(item) },
        # The notes written around what the user typed, as the text they edit: "# " starts a heading, "- " a point.
        notes: recording.enhanced_notes_text.presence,
        template: recording.template_name,
        typed_notes: recording.notes,
        attendees: recording.attendee_names
      )
      meeting[:transcript] = transcript(recording) if arguments["include_transcript"] == true
      { meeting: }
    end

    def get_transcript(arguments)
      id = Integer(arguments["id"], exception: false)
      raise invalid("id must be a meeting's id.") unless id

      recording = @user.recordings.find(id)
      from, to = time(arguments, "from"), time(arguments, "to")
      segments = recording.transcript_segments
      segments = segments.where(starts_at_ms: from..) if from
      segments = segments.where(starts_at_ms: ..to) if to
      page = segments.limit(TRANSCRIPT_PAGE + 1).to_a
      labels = recording.speaker_labels
      lines = page.first(TRANSCRIPT_PAGE).map do |segment|
        "[#{TranscriptSegment.timestamp(segment.starts_at_ms)}] #{labels.fetch(segment.speaker, segment.speaker)}: #{segment.text}"
      end
      next_from = TranscriptSegment.timestamp(page.last.starts_at_ms) if page.size > TRANSCRIPT_PAGE
      { meeting: meeting_summary(recording), transcript: lines.join("\n"), next_from: }
    end

    def list_action_items(arguments)
      items = ActionItem.joins(:recording).merge(@user.recordings).includes(:recording)
        .order("recordings.created_at DESC, recordings.id DESC, action_items.position")
        .limit(Integer(arguments["limit"], exception: false)&.clamp(1, MAX_ACTION_ITEMS) || 50)
      items = owned_by(with_status(items, arguments["status"]), arguments["owner"])
      { action_items: items.map { |item| action_item(item).merge(meeting_id: item.recording.id, meeting_title: item.recording.title) } }
    end

    def with_status(items, status)
      case status
      when nil, "open" then items.where(completed_at: nil)
      when "done" then items.where.not(completed_at: nil)
      when "all" then items
      else raise invalid("status must be open, done or all.")
      end
    end

    def owned_by(items, owner)
      return items if owner.blank?

      items.where("action_items.owner ILIKE ?", "%#{ActionItem.sanitize_sql_like(owner.to_s.squish.first(QUERY_LENGTH))}%")
    end

    def meeting_summary(recording)
      {
        id: recording.id,
        title: recording.title,
        held_at: recording.held_at.iso8601,
        status: recording.status,
        url: @recording_url.call(recording)
      }
    end

    def action_item(item)
      {
        description: item.description,
        owner: item.owner,
        due_on: item.due_on&.iso8601,
        done: item.completed_at.present?,
        at: item.transcript_at_ms && TranscriptSegment.timestamp(item.transcript_at_ms)
      }
    end

    def transcript(recording)
      labels = recording.speaker_labels
      segments = recording.transcript_segments.limit(MAX_TRANSCRIPT_SEGMENTS)
      segments.map do |segment|
        "[#{TranscriptSegment.timestamp(segment.starts_at_ms)}] #{labels.fetch(segment.speaker, segment.speaker)}: #{segment.text}"
      end.join("\n")
    end

    # A search match as the tool returns it: a transcript passage gets a url to that moment on the meeting page.
    def linked(recording, match)
      segment = match[:segment]
      return match unless segment

      match.except(:segment).merge(url: "#{@recording_url.call(recording)}##{ActionView::RecordIdentifier.dom_id(segment)}")
    end

    def limit(arguments)
      Integer(arguments["limit"], exception: false)&.clamp(1, MAX_LIMIT) || DEFAULT_LIMIT
    end

    def date(arguments, name)
      Date.iso8601(arguments[name].to_s).beginning_of_day
    rescue Date::Error
      raise invalid("#{name} must be a date like 2026-12-04.")
    end

    # A time into the meeting, like 12:04 or 1:02:30, in milliseconds.
    def time(arguments, name)
      value = arguments[name].to_s.strip
      return if value.empty?

      parts = value.split(":")
      raise invalid("#{name} must be a time into the meeting like 12:04 or 1:02:30.") unless parts.size.between?(1, 3) && parts.all?(/\A\d{1,6}\z/)

      parts.map(&:to_i).reduce(0) { |total, part| (total * 60) + part }.clamp(0, 1.day.to_i) * 1000
    end

    def invalid(message)
      Mcp::Server::Error.new(Mcp::Server::INVALID_PARAMS, message)
    end
end
