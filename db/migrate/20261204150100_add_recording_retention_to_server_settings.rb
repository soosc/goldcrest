class AddRecordingRetentionToServerSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :server_settings, :retention_days, :integer
    add_check_constraint :server_settings, "retention_days BETWEEN 1 AND 3650", name: "server_settings_retention_interval"
    add_index :recordings, :created_at
  end
end
