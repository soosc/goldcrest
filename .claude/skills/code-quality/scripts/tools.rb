require "json"
require "open3"
require "yaml"
require_relative "findings"

module Quality
  # Runs the tools in docs/code-quality.md's table and turns their output into findings at the levels the table gives.
  # The parse_* methods take raw output so the tests can feed them samples.
  module Tools
    Result = Struct.new(:findings, :notes) do
      def initialize = super([], [])
    end

    STEPS = {
      rubocop: "RuboCop",
      brakeman: "Brakeman",
      bundler_audit: "bundler-audit",
      importmap_audit: "importmap audit",
      tests: "Rails tests",
      seeds: "Seeds"
    }.freeze

    # CI eager-loads the app in tests (config/environments/test.rb), like production does, so a bad constant fails here.
    TEST_ENV = { "RAILS_ENV" => "test", "CI" => "1" }.freeze
    BRAKEMAN_SEVERITY = { "High" => "blocker", "Medium" => "medium", "Weak" => "low" }.freeze
    BLOCKING_CRITICALITIES = %w[ critical high ].freeze
    # An app's .code-quality.yml adds to these, usually to give its own cops' department a level (see load_config).
    RUBOCOP_DEPARTMENT_SEVERITY = { "Security" => "blocker", "Lint" => "medium" }.freeze
    # Cops that enforce a rule in docs/code-quality.md, at that rule's level. Other cops go by department.
    RUBOCOP_SEVERITY = {
      "Rails/OutputSafety" => "blocker",
      "Rails/NotNullColumn" => "blocker",
      "Rails/SaveBang" => "medium",
      "Rails/SkipsModelValidations" => "medium",
      "Rails/HasManyOrHasOneDependent" => "medium",
      "Rails/UniqueValidationWithoutIndex" => "medium",
      "Rails/ReversibleMigration" => "medium",
      "Rails/ReversibleMigrationMethodDefinition" => "medium"
    }.freeze
    TAIL = 40
    CONFIG_FILE = ".code-quality.yml"

    module_function

    # Reads the app's .code-quality.yml, if it has one, on top of the levels above:
    #
    #   rubocop:
    #     departments:
    #       Myapp: blocker        # the app's own cops
    #     cops:
    #       Rails/FindEach: medium
    def load_config(path = CONFIG_FILE)
      app = File.exist?(path) ? YAML.safe_load_file(path) || {} : {}
      rubocop = app.fetch("rubocop", nil) || {}
      departments, cops = %w[ departments cops ].map do |key|
        levels = rubocop.fetch(key, nil) || {}
        raise ArgumentError, "#{path}: rubocop.#{key} must map names to levels" unless levels.is_a?(Hash)

        levels.each do |name, level|
          raise ArgumentError, "#{path}: #{name} has level #{level.inspect}, not one of #{SEVERITIES.join(", ")}" unless SEVERITIES.include?(level)
        end
      end

      { departments: RUBOCOP_DEPARTMENT_SEVERITY.merge(departments), cops: RUBOCOP_SEVERITY.merge(cops) }
    end

    def config
      @config ||= load_config
    end

    def run_all
      Result.new.tap do |result|
        STEPS.each do |step, name|
          $stderr.puts "==> #{name}"
          send(step, result)
        end
      end
    end

    def rubocop(result)
      stdout, stderr, = capture("bin/rubocop", "--format", "json")
      result.findings.concat parse_rubocop(stdout)
    rescue JSON::ParserError, KeyError
      result.findings << failed("rubocop", "RuboCop didn't run", stdout + stderr)
    end

    def brakeman(result)
      stdout, stderr, = capture("bundle", "exec", "brakeman", "--format", "json", "--quiet", "--no-pager", "--no-exit-on-warn", "--no-exit-on-error")
      result.findings.concat parse_brakeman(stdout)
    rescue JSON::ParserError, KeyError
      result.findings << failed("brakeman", "Brakeman didn't run", stdout + stderr)
    end

    # The advisory database comes from GitHub, so a network failure is a note rather than a finding.
    def bundler_audit(result)
      _, _, updated = capture("bin/bundler-audit", "update", "--quiet")
      result.notes << "Couldn't update the gem advisory database; bundler-audit used the copy it had." unless updated.success?

      stdout, stderr, = capture("bin/bundler-audit", "check", "--format", "json")
      result.findings.concat parse_bundler_audit(stdout)
    rescue JSON::ParserError, KeyError, TypeError
      result.notes << "bundler-audit didn't run: #{tail(stdout.to_s + stderr.to_s, 5).squeeze("\n")}"
    end

    # Asks the npm registry, so a network failure is a note rather than a finding. Apps that bundle their JavaScript
    # some other way have no bin/importmap.
    def importmap_audit(result)
      return result.notes << "No bin/importmap, so the importmap audit was skipped." unless File.exist?("bin/importmap")

      stdout, stderr, status = capture("bin/importmap", "audit")
      return if status.success?

      found = parse_importmap_audit(stdout)
      if found.any?
        result.findings.concat found
      else
        result.notes << "importmap audit didn't run: #{tail(stdout + stderr, 5)}"
      end
    end

    def tests(result)
      if database_to_prepare?
        stdout, stderr, status = capture("bin/rails", "db:test:prepare", env: TEST_ENV)
        return result.findings << failed("tests", "The test database couldn't be set up", stdout + stderr, file: "db/schema.rb") unless status.success?
      else
        result.notes << "No schema or migrations yet, so the test database wasn't prepared before the tests."
      end

      stdout, stderr, status = capture("bin/rails", "test", env: TEST_ENV)
      return if status.success?

      found = parse_minitest(stdout, source: "tests")
      result.findings.concat found.any? ? found : [ failed("tests", "The Rails tests failed", stdout + stderr) ]
    end

    # A new app has no schema until its first migration, and db:test:prepare fails without one, though bin/rails test
    # sets up the empty test database itself. Migrations without a schema file still fail, since the schema is missing.
    def database_to_prepare?(root = ".")
      %w[ db/schema.rb db/structure.sql db/migrate/*.rb ].any? { Dir.glob(File.join(root, it)).any? }
    end

    def seeds(result)
      stdout, stderr, status = capture("bin/rails", "db:seed:replant", env: TEST_ENV)
      result.findings << failed("seeds", "Seeding the database failed", stdout + stderr, file: "db/seeds.rb") unless status.success?
    end

    def parse_rubocop(json)
      JSON.parse(json).fetch("files").flat_map do |file|
        file.fetch("offenses").map do |offense|
          severity = rubocop_severity(offense.fetch("cop_name"))

          Finding.new(severity:, source: "rubocop", title: offense.fetch("message"), file: file.fetch("path"), line: offense.dig("location", "start_line"))
        end
      end
    end

    def rubocop_severity(cop, levels = config)
      levels.fetch(:cops).fetch(cop) { levels.fetch(:departments).fetch(cop.split("/").first, "low") }
    end

    def parse_brakeman(json)
      report = JSON.parse(json)

      warnings = report.fetch("warnings").map do |warning|
        Finding.new(
          severity: BRAKEMAN_SEVERITY.fetch(warning["confidence"], "medium"),
          source: "brakeman",
          title: "#{warning["warning_type"]}: #{warning["message"]}",
          file: warning["file"],
          line: warning["line"],
          detail: [ ("`#{warning["code"]}`" if warning["code"]), warning["link"] ].compact.join("\n\n")
        )
      end

      errors = report.fetch("errors").map do |error|
        Finding.new(severity: "medium", source: "brakeman", title: "Brakeman couldn't analyze a file", detail: "#{error["error"]} #{error["location"]}")
      end

      warnings + errors
    end

    def parse_bundler_audit(json)
      JSON.parse(json[json.index("{")..]).fetch("results").map do |result|
        if result["type"] == "unpatched_gem"
          advisory = result.fetch("advisory")
          ids = [ ("CVE-#{advisory["cve"]}" if advisory["cve"]), ("GHSA-#{advisory["ghsa"]}" if advisory["ghsa"]) ].compact
          patched = Array(advisory["patched_versions"]).map(&:to_s)

          Finding.new(
            severity: BLOCKING_CRITICALITIES.include?(advisory["criticality"].to_s) ? "blocker" : "medium",
            source: "bundler-audit",
            title: "#{result.dig("gem", "name")} #{result.dig("gem", "version")}: #{advisory["title"]}",
            file: "Gemfile.lock",
            detail: [ ids.join(", "), (patched.any? ? "Fixed in #{patched.join(", ")}." : "No fixed version yet."), advisory["url"] ].compact.reject(&:empty?).join(" ")
          )
        else
          Finding.new(severity: "blocker", source: "bundler-audit", title: "Gems are fetched from an insecure source: #{result["source"]}", file: "Gemfile")
        end
      end
    end

    # bin/importmap audit prints a table: | Package | Severity | Vulnerable versions | Vulnerability |
    def parse_importmap_audit(output)
      output.lines.grep(/\A\| /).drop(1).map do |row|
        name, severity, versions, vulnerability = row.split("|")[1, 4].map(&:strip)

        Finding.new(
          severity: %w[ critical high ].include?(severity) ? "blocker" : "medium",
          source: "importmap audit",
          title: "#{name}: #{vulnerability}",
          file: "config/importmap.rb",
          detail: "#{severity.capitalize} severity, affects #{versions}."
        )
      end
    end

    # Failures and errors from Minitest's default reporter ("  1) Failure:") or Rails' ("Failure:").
    def parse_minitest(output, source:)
      output.to_enum(:scan, /^ *(?:\d+\) )?(Failure|Error):\n.*?(?=\n\n|\z)/m).map do
        kind, block = Regexp.last_match[1], Regexp.last_match[0]
        details = block.lines.drop(1)
        test = details.first.to_s[/\A[^\s\[]+/].to_s.chomp(":")
        file, line = block.match(%r{(test/\S+_test\.rb):(\d+)})&.captures

        Finding.new(
          severity: "blocker",
          source:,
          title: "#{kind == "Error" ? "Test raised an error" : "Test failed"}: #{test}",
          file:,
          line:,
          detail: fence(details.first(20).join)
        )
      end
    end

    def capture(*command, env: {}, chdir: ".")
      Open3.capture3(env, *command, chdir:)
    end

    def failed(source, title, output, file: nil)
      Finding.new(severity: "blocker", source:, title:, file:, detail: fence(tail(output)))
    end

    def tail(output, lines = TAIL)
      output.lines.last(lines).join.strip
    end

    def fence(text)
      "```\n#{text.strip}\n```"
    end
  end
end
