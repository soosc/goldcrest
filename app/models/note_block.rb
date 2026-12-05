# One heading, point or paragraph of a meeting's enhanced notes: the notes the model writes around what the person
# typed. Each block knows whether its words are the person's or the model's, and which moments of the transcript it
# draws on, so the meeting page can tell them apart and link each addition to what was said.
class NoteBlock < Data.define(:style, :depth, :text, :from_notes, :transcript_at_ms)
  STYLES = %w[ heading point paragraph ].freeze
  MAX_DEPTH = 2
  TEXT_LENGTH = 2_000
  MAX_CITATIONS = 10
  MAX_BLOCKS = 300
  # A block's citations are clamped to a day, like transcript times.
  MAX_SECONDS = 1.day.to_i

  class << self
    # Tidies one block of the notes model's answer, or returns nil for one that can't be used.
    def from_model(hash)
      return unless hash.is_a?(Hash)

      text = hash["text"].to_s.squish.truncate(TEXT_LENGTH)
      return if text.empty?

      style = hash["style"].in?(STYLES) ? hash["style"] : "point"
      new(style:, depth: depth_for(style, hash["depth"]), text:, from_notes: hash["from_your_notes"] == true,
        transcript_at_ms: citations(hash["transcript_at_seconds"]))
    end

    # Reads a block back from a recording's enhanced_notes column.
    def load(hash)
      new(style: hash["style"].to_s, depth: hash["depth"].to_i, text: hash["text"].to_s, from_notes: hash["from_notes"] == true,
        transcript_at_ms: Array(hash["transcript_at_ms"]))
    end

    # Turns the text someone edited back into blocks. A line they left alone keeps where it came from and what it cites;
    # a line they wrote or changed becomes theirs.
    def parse(text, previous = [])
      unchanged = previous.index_by(&:to_line)
      text.to_s.each_line.filter_map { |line| unchanged[line.chomp.rstrip] || parse_line(line.chomp) }.first(MAX_BLOCKS)
    end

    private
      def depth_for(style, depth)
        style == "point" ? Integer(depth, exception: false).to_i.clamp(0, MAX_DEPTH) : 0
      end

      def citations(seconds)
        Array(seconds).filter_map { |second| Integer(second, exception: false) }.reject(&:negative?)
          .map { |second| second.clamp(0, MAX_SECONDS) * 1000 }.uniq.first(MAX_CITATIONS)
      end

      def parse_line(line)
        stripped = line.lstrip
        style, text =
          if stripped.start_with?("#") then [ "heading", stripped.sub(/\A#+/, "") ]
          elsif stripped.match?(/\A[-*•](\s|\z)/) then [ "point", stripped[1..] ]
          else [ "paragraph", stripped ]
          end
        text = text.squish.truncate(TEXT_LENGTH)
        return if text.empty?

        indent = (line.length - stripped.length) / 2
        new(style:, depth: depth_for(style, indent), text:, from_notes: true, transcript_at_ms: [])
      end
  end

  # The block as a line of the plain text people edit: "# " starts a heading, "- " a point, indented two spaces for
  # each level, and anything else is a paragraph.
  def to_line
    case style
    when "heading" then "# #{text}"
    when "point" then "#{"  " * depth}- #{text}"
    else text
    end
  end
end
