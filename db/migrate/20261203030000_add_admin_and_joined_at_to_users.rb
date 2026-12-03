class AddAdminAndJoinedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :admin, :boolean, default: false, null: false
    add_column :users, :joined_at, :datetime

    reversible do |direction|
      direction.up do
        # Until now a server had one account, made at setup. It has joined, and it becomes the admin.
        execute "UPDATE users SET joined_at = created_at"
        execute "UPDATE users SET admin = TRUE WHERE id = (SELECT MIN(id) FROM users)"
      end
    end
  end
end
