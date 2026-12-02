require Rails.root.join("lib/worktree_database").to_s

namespace :db do
  desc "Drop the databases of git worktrees that no longer exist. Run it from the main checkout."
  task prune_worktrees: :environment do
    worktrees = WorktreeDatabase.worktrees(Rails.root)
    abort "Run this from the main checkout. Only it can see every worktree." unless worktrees

    connection = ActiveRecord::Base.connection
    orphans = WorktreeDatabase.orphaned(connection.select_values("SELECT datname FROM pg_database"), worktrees)
    puts "No databases to drop." if orphans.empty?
    orphans.each do |database|
      connection.drop_database(database)
      puts "Dropped #{database}."
    end
  end
end
