# Coverage first, before any app code loads. The rails profile follows parallelize's forked workers and merges their
# results, and writes the report to coverage/ (script/test-in-containers hands it back to the checkout).
require "simplecov"
SimpleCov.start "rails" do
  enable_coverage :branch

  # Floors for the whole suite, a few points under where coverage stands, so a PR that adds a lot of untested code
  # fails. Only bin/ci sets CHECK_COVERAGE: a run of some of the tests would always fall short. Raise them as coverage
  # grows.
  if ENV["CHECK_COVERAGE"]
    coverage :line, minimum: 90
    coverage :branch, minimum: 77
  end
end

ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require_relative "../lib/worktree_database"
WorktreeDatabase.create_test_database
require "rails/test_help"
require_relative "test_helpers/session_test_helper"
require_relative "test_helpers/api_token_test_helper"
require_relative "test_helpers/audio_test_helper"
require_relative "test_helpers/openrouter_test_helper"
require_relative "test_helpers/google_calendar_test_helper"
require_relative "test_helpers/oauth_test_helper"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Swaps a constant, such as a limit, for the length of the block.
    def stub_const(klass, name, value)
      original = klass.send(:remove_const, name)
      klass.const_set(name, value)
      yield
    ensure
      klass.send(:remove_const, name)
      klass.const_set(name, original)
    end

    # Sets the admin's transcription settings for the length of the block.
    def with_transcription(location, desktop_uploads_audio: true)
      settings = ServerSetting.current
      previous = settings.attributes.slice("transcription_location", "desktop_uploads_audio")
      settings.update!(transcription_location: location, desktop_uploads_audio:)
      yield
    ensure
      settings.update!(previous)
    end
  end
end
