require "json"

# What the code quality check found, and the markdown report built from it. See docs/code-quality.md.
# Plain Ruby without the bundle, so the report can run in a bare ruby container.
module Quality
  SEVERITIES = %w[ blocker medium low ].freeze
  HEADINGS = { "blocker" => "Blockers", "medium" => "Medium", "low" => "Low" }.freeze
  # Starts the report, so a copy posted as a PR comment can be found and updated.
  MARKER = "<!-- code-quality -->".freeze
  # GitHub comments stop at 65,536 characters. Every finding up to the per-group cap is listed; details fill what's left
  # of MAX_LENGTH, blockers first, and findings past that are listed without one.
  MAX_PER_SEVERITY = 30
  MAX_DETAIL = 1_500
  MAX_LENGTH = 60_000

  Finding = Data.define(:severity, :source, :title, :file, :line, :detail) do
    def self.from_h(hash)
      hash = hash.transform_keys(&:to_s)
      new(**hash.slice(*members.map(&:to_s)).transform_keys(&:to_sym))
    end

    # The tools name themselves; the review's findings arrive without a source.
    def initialize(severity:, title:, source: "review", file: nil, line: 0, detail: "")
      severity = severity.to_s.downcase
      raise ArgumentError, "unknown severity #{severity.inspect}" unless SEVERITIES.include?(severity)

      file = file.to_s.strip.delete_prefix("./")
      super(severity:, source: source.to_s, title: title.to_s.strip, file: (file unless file.empty?), line: line.to_i, detail: detail.to_s.strip)
    end

    def location
      line.positive? ? "#{file}:#{line}" : file if file
    end
  end

  Report = Data.define(:findings, :notes) do
    # Reads the JSON files that check and the review write: {"findings": [...], "notes": [...]}.
    # A missing file means that part of the check never finished, which blocks like any other failure.
    def self.load(paths)
      findings, notes = [], []

      paths.each do |path|
        data = JSON.parse(File.read(path))
        notes.concat Array(data["notes"]).map(&:to_s)
        Array(data["findings"]).each do |hash|
          findings << Finding.from_h(hash)
        rescue ArgumentError, TypeError => error
          notes << "Skipped a finding in #{File.basename(path)} that couldn't be read (#{error.message}): #{hash.to_json[0, 200]}"
        end
      rescue Errno::ENOENT, JSON::ParserError => error
        findings << Finding.new(severity: "blocker", source: "check", title: "#{File.basename(path)} is missing or unreadable, so part of the check didn't finish",
          detail: "#{error.message}. See the check's output.")
      end

      new(findings: findings.sort_by { SEVERITIES.index(it.severity) }, notes:)
    end

    def blockers?
      findings.any? { it.severity == "blocker" }
    end

    def to_markdown(blob_url: nil)
      budget = MAX_LENGTH - render(blob_url) { [] }.size
      render(blob_url) do |finding|
        detail = detail_lines(finding)
        size = detail.sum { it.size + 1 }
        next [] if size > budget

        budget -= size
        detail
      end
    end

    private
      # Yields each listed finding for the lines of its detail.
      def render(blob_url)
        counts = SEVERITIES.map { |severity| "#{findings.count { it.severity == severity }} #{severity}" }
        lines = [ MARKER, "## Code quality: #{counts.join(", ")}", "" ]
        lines << (blockers? ? "Fix the blockers before merging." : "No blockers.") << ""

        SEVERITIES.each do |severity|
          group = findings.select { it.severity == severity }
          lines << "### #{HEADINGS.fetch(severity)}" << ""
          lines << "None." << "" if group.empty?
          group.first(MAX_PER_SEVERITY).each { lines << "- #{head(it, blob_url)}" << "" << yield(it) }
          lines << "…and #{group.size - MAX_PER_SEVERITY} more. Run `/code-quality` to see them all." << "" if group.size > MAX_PER_SEVERITY
        end

        if notes.any?
          lines << "<details><summary>Notes</summary>" << ""
          notes.each { lines << "- #{it}" }
          lines << "" << "</details>" << ""
        end

        lines.flatten.join("\n")
      end

      def head(finding, blob_url)
        location = finding.location
        if location && blob_url
          anchor = finding.line.positive? ? "#L#{finding.line}" : ""
          location = "[`#{location}`](#{blob_url.chomp("/")}/#{finding.file}#{anchor})"
        elsif location
          location = "`#{location}`"
        end

        [ "**#{finding.title}**", location, finding.source ].compact.join(" · ")
      end

      # The detail indented under its list item, followed by a blank line.
      def detail_lines(finding)
        detail = finding.detail.length > MAX_DETAIL ? "#{finding.detail[0, MAX_DETAIL]}…" : finding.detail
        return [] if detail.empty?

        [ *close_fence(detail).lines(chomp: true).map { it.empty? ? "" : "  #{it}" }, "" ]
      end

      # Truncating can cut a code block in half, which would swallow the rest of the report.
      def close_fence(text)
        text.scan(/^```/).size.odd? ? "#{text}\n```" : text
      end
  end
end
