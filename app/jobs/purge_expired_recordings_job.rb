class PurgeExpiredRecordingsJob < ApplicationJob
  queue_as :default

  def perform
    settings = ServerSetting.current
    return unless settings.retention_days

    now = Time.current
    Recording.where(created_at: ...(now - settings.retention_days.days)).in_batches(of: 100) do |batch|
      # A policy update takes effect between batches. Lock the remaining rows so concurrent cleanup
      # jobs never destroy the same attachment twice.
      enabled = settings.with_lock do
        next false unless settings.retention_days

        batch.where(created_at: ...(now - settings.retention_days.days)).lock.each(&:destroy!)
        true
      end
      break unless enabled
    end
  end
end
