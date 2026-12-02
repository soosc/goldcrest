# A failure that trying again won't fix. Its message is shown to the recording's owner, so it says what went wrong and
# what to do, and never carries secrets or stack traces.
class Recording::ProcessingError < StandardError; end
