class CreateGoogleCalendarConnections < ActiveRecord::Migration[8.1]
  def change
    # A person's connected Google Calendar. The tokens are encrypted by Active Record.
    create_table :google_calendar_connections do |t|
      t.references :user, null: false, foreign_key: true, index: { unique: true }
      t.string :email, null: false
      t.text :refresh_token, null: false
      t.text :access_token
      t.datetime :access_token_expires_at
      t.timestamps
    end
  end
end
