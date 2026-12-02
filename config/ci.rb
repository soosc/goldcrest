# Run using `script/test-in-containers bin/ci` before committing. GitHub Actions runs it the same way
# (.github/workflows/ci.yml says when). It runs in a container, so it can't call bin/setup, which needs Docker. The
# script installs gems, and test_helper.rb creates the test database in the run's own Postgres.

CI.run do
  step "Style: Ruby versions match", "script/check-ruby-version"
  step "Style: Ruby", "bin/rubocop"

  step "Security: Gem audit", "bin/bundler-audit"
  step "Security: Importmap vulnerability audit", "bin/importmap audit"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"
  # Fails below the coverage floors in test/test_helper.rb. The report is in coverage/index.html.
  step "Tests: Rails", "env CHECK_COVERAGE=1 bin/rails test"
  step "Tests: Seeds", "env RAILS_ENV=test bin/rails db:seed:replant"

  # Optional: Run system tests
  # step "Tests: System", "bin/rails test:system"

  # Optional: set a green GitHub commit status to unblock PR merge.
  # Requires the `gh` CLI and `gh extension install basecamp/gh-signoff`.
  # if success?
  #   step "Signoff: All systems go. Ready for merge and deploy.", "gh signoff"
  # else
  #   failure "Signoff: CI failed. Do not merge or deploy.", "Fix the issues and try again."
  # end
end
