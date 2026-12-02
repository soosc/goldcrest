require "test_helper"
require Rails.root.join("lib/worktree_database").to_s

class WorktreeDatabaseTest < ActiveSupport::TestCase
  test "the main checkout keeps the plain names" do
    Dir.mktmpdir do |root|
      Dir.mkdir(File.join(root, ".git"))
      assert_equal "", WorktreeDatabase.suffix(root)
    end
  end

  test "a linked worktree is named after its entry in .git/worktrees" do
    Dir.mktmpdir do |root|
      File.write(File.join(root, ".git"), "gitdir: /Users/someone/goldcrest/.git/worktrees/fix-login_redirect-r6d5\n")
      assert_equal "_fix-login_redirect-r6d5", WorktreeDatabase.suffix(root)
    end
  end

  test "no .git, as in the production image, keeps the plain names" do
    Dir.mktmpdir { |root| assert_equal "", WorktreeDatabase.suffix(root) }
  end

  test "names that are folded or cut stay apart" do
    long = "feat-a-very-long-task-name-for-the-signup-flow"
    names = [ "Fix.Login", "fix_login", "fix-login", "#{long}-a1b2", "#{long}-c3d4" ].map { |name| WorktreeDatabase.sanitize(name) }

    assert_equal names.uniq, names
    assert_equal "fix_login", names[1]
    assert_match(/\Afix_login_\h{6}\z/, names[0])
  end

  test "names stay inside Postgres's 63 byte limit" do
    name = WorktreeDatabase.sanitize("a-very-long-branch-name-that-goes-on-and-on-and-on-forever")
    assert_operator "goldcrest_development_#{name}".bytesize, :<=, 63
    assert_operator "goldcrest_test_#{name}_99".bytesize, :<=, 63
  end

  test "worktrees lists the main checkout's worktrees, and nothing from a linked worktree" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(%w[one two].map { |name| File.join(root, ".git/worktrees", name) })
      assert_equal %w[one two], WorktreeDatabase.worktrees(root).sort
    end

    Dir.mktmpdir do |root|
      File.write(File.join(root, ".git"), "gitdir: /elsewhere/.git/worktrees/one\n")
      assert_nil WorktreeDatabase.worktrees(root)
    end
  end

  test "orphaned finds databases of worktrees that are gone, and keeps every live checkout's" do
    databases = %w[
      postgres other_app_development_gone
      goldcrest_development goldcrest_test goldcrest_test_0 goldcrest_test_11
      goldcrest_development_live-one goldcrest_test_live-one goldcrest_test_live-one_3
      goldcrest_development_gone goldcrest_test_gone goldcrest_test_gone_12
    ]

    assert_equal %w[goldcrest_development_gone goldcrest_test_gone goldcrest_test_gone_12],
      WorktreeDatabase.orphaned(databases, [ "live-one" ])
  end

  test "exists? answers without leaving a connection open" do
    config = ActiveRecord::Base.connection_db_config
    missing = ActiveRecord::DatabaseConfigurations::HashConfig.new(
      "test", "missing", config.configuration_hash.merge(database: "goldcrest_no_such_database"))
    before = connections_to_this_database

    assert WorktreeDatabase.exists?(config)
    assert_not WorktreeDatabase.exists?(missing)
    assert_equal before, connections_to_this_database(settling_to: before)
  end

  private
    # A closed connection's server process can take a moment to leave pg_stat_activity, so wait up to a second for the
    # count to settle. Postgres keeps one snapshot of the view per transaction, and each test runs in one, so clear it
    # before every count.
    def connections_to_this_database(settling_to: nil)
      sql = "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database()"
      count = nil
      20.times do
        ActiveRecord::Base.connection.execute("SELECT pg_stat_clear_snapshot()")
        count = ActiveRecord::Base.connection.select_value(sql)
        break if settling_to.nil? || count == settling_to

        sleep 0.05
      end
      count
    end
end
