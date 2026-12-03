class CreateDeviceAuthorizations < ActiveRecord::Migration[8.1]
  def change
    # A desktop app's request to connect to someone's account, from when it shows a code until it collects its token.
    create_table :device_authorizations do |t|
      t.string :device_code_digest, null: false, index: { unique: true }
      t.string :user_code, null: false, index: { unique: true }
      t.string :client_name, null: false
      t.references :user, foreign_key: true
      t.datetime :expires_at, null: false, index: true
      t.datetime :approved_at
      t.datetime :denied_at
      t.datetime :redeemed_at
      t.timestamps
    end
  end
end
