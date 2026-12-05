class CreateOauthTables < ActiveRecord::Migration[8.1]
  def change
    # Apps that registered themselves to connect to the MCP server, such as Claude or ChatGPT.
    create_table :oauth_clients do |t|
      t.string :client_id, null: false, index: { unique: true }
      t.string :name, null: false
      t.jsonb :redirect_uris, null: false, default: []
      t.timestamps
    end

    # A person's approval of one app: its refresh token, and the access tokens issued under it.
    create_table :oauth_grants do |t|
      t.references :user, null: false, foreign_key: true
      t.references :oauth_client, null: false, foreign_key: true
      t.string :refresh_token_digest, null: false, index: { unique: true }
      t.datetime :refresh_token_expires_at, null: false
      t.timestamps
      t.index %i[ user_id oauth_client_id ], unique: true
    end

    # The short-lived code an approval sends back to the app, which it trades for tokens once.
    create_table :oauth_authorization_codes do |t|
      t.references :user, null: false, foreign_key: true
      t.references :oauth_client, null: false, foreign_key: true
      t.string :code_digest, null: false, index: { unique: true }
      t.string :code_challenge, null: false
      t.string :redirect_uri, null: false
      t.datetime :expires_at, null: false
      t.timestamps
    end

    # OAuth access tokens are API tokens that belong to a grant and expire.
    add_reference :api_tokens, :oauth_grant, foreign_key: true
    add_column :api_tokens, :expires_at, :datetime
  end
end
