class CreateNoteTemplates < ActiveRecord::Migration[8.1]
  def change
    # An outline for a meeting's notes. A template without a user is an admin's, for everyone on the server.
    create_table :note_templates do |t|
      t.references :user, foreign_key: true, index: false
      t.string :name, null: false
      t.text :sections, null: false
      t.timestamps
      t.index %i[ user_id name ], unique: true, nulls_not_distinct: true
    end

    # Each recording keeps a copy of the template its notes were written with, so editing or deleting the template
    # later doesn't change how its notes are written again.
    add_column :recordings, :template_name, :string
    add_column :recordings, :template_sections, :text
    # A built-in template's key or a saved template's id.
    add_column :users, :default_template_key, :string
  end
end
