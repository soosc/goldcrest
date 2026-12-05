class AddOidcIdentityToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :oidc_issuer, :string
    add_column :users, :oidc_subject, :string
    add_index :users, [ :oidc_issuer, :oidc_subject ], unique: true
    add_check_constraint :users, "(oidc_issuer IS NULL) = (oidc_subject IS NULL)", name: "users_complete_oidc_identity"
  end
end
