class AddCalendarAttendeesToRecordings < ActiveRecord::Migration[8.1]
  def change
    add_column :recordings, :calendar_attendees, :jsonb, default: [], null: false
  end
end
