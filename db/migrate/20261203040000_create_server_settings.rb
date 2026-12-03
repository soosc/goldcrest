class CreateServerSettings < ActiveRecord::Migration[8.1]
  def change
    # One row of server-wide settings that an admin changes from the Settings page.
    create_table :server_settings do |t|
      t.string :transcription_location, null: false, default: "server"
      t.boolean :desktop_uploads_audio, null: false, default: true
      t.timestamps
      t.check_constraint "id = 1", name: "server_settings_single_row"
    end

    # Where each recording was transcribed, so changing the setting later doesn't change how an old recording is retried.
    add_column :recordings, :transcribed_on, :string, null: false, default: "server"
  end
end
