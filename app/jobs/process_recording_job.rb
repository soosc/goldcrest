class ProcessRecordingJob < ApplicationJob
  queue_as :default

  retry_on Recording::TransientError, wait: :polynomially_longer, attempts: 8 do |job, error|
    job.arguments.first.fail!("#{error.message} Gave up after several tries; try again from the recording's page.")
  end

  discard_on ActiveJob::DeserializationError

  # transcribe: false writes the notes again from the transcript the recording has.
  def perform(recording, transcribe: true)
    recording.process!(transcribe:)
  rescue Recording::TransientError
    raise # retry_on handles these.
  rescue Recording::ProcessingError => error
    recording.fail!(error.message)
  rescue StandardError
    # Without this the recording would show as processing forever. Re-raised so the error is logged and reported.
    recording.fail!("Something went wrong while processing this recording. Try again, and if it fails again, check the server's logs.")
    raise
  end
end
