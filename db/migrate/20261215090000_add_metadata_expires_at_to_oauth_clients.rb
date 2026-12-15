class AddMetadataExpiresAtToOauthClients < ActiveRecord::Migration[8.1]
  def change
    # Set for apps whose client_id is the address of their metadata document: when to read the document again.
    add_column :oauth_clients, :metadata_expires_at, :datetime
  end
end
