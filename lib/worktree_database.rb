require "digest"

# Every checkout shares the one Postgres in compose.yml. Each git worktree gets its own development database so that a
# branch's migrations and data stay on that branch until it merges. The main checkout keeps the plain names. The test
# database carries the same suffix, but lives in script/test-in-containers' throwaway Postgres for one run.
#
# config/database.yml requires this before the app loads, so Zeitwerk ignores it (config/application.rb).
module WorktreeDatabase
  PREFIXES = %w[goldcrest_development goldcrest_test].freeze
  # Postgres cuts names off at 63 bytes. This leaves room for the development prefix and its "_", and for the "_N" that
  # parallel tests add to the test database's name.
  MAX_NAME_LENGTH = [ 60 - "goldcrest_development_".bytesize, 12 ].max
  DIGEST_LENGTH = 6

  module_function

  # "" in the main checkout and "_<worktree>" in a linked worktree. A linked worktree's .git is a file holding
  # "gitdir: <main checkout>/.git/worktrees/<name>". The main checkout's .git is a directory.
  def suffix(root)
    git = File.join(root.to_s, ".git")
    return "" unless File.file?(git)

    name = sanitize(File.read(git)[%r{/worktrees/([^/]+?)\s*\z}, 1].to_s)
    name.empty? ? "" : "_#{name}"
  end

  # The worktree's name as it goes into a database name. Names git usually makes (lowercase, digits, - and _) are kept
  # as they are; Rails quotes database names, so the dashes are safe. Any other name is folded to those characters and
  # cut to length, which could make two worktrees' names the same, so it ends with a digest of the original.
  def sanitize(name)
    clean = name.downcase.gsub(/[^a-z0-9_-]+/, "_")
    return clean if clean == name && clean.length <= MAX_NAME_LENGTH

    "#{clean[0, MAX_NAME_LENGTH - DIGEST_LENGTH - 1]}_#{Digest::SHA256.hexdigest(name)[0, DIGEST_LENGTH]}"
  end

  # The names in the main checkout's .git/worktrees, or nil when root isn't a main checkout. A linked worktree's .git
  # is a file and can't see the other worktrees.
  def worktrees(root)
    git = Pathname(root).join(".git")
    git.join("worktrees").glob("*/").map { |dir| dir.basename.to_s } if git.directory?
  end

  # Of every database on the server, those belonging to worktrees that no longer exist. Parallel tests add "_<worker>"
  # to the test database's name, so a name that could be a live checkout's worker database is kept.
  def orphaned(databases, worktrees)
    suffixes = [ "" ] + worktrees.map { |name| "_#{sanitize(name)}" }
    kept = PREFIXES.product(suffixes).map { |prefix, suffix| /\A#{prefix}#{Regexp.escape(suffix)}(?:_\d+)?\z/ }
    databases.select do |database|
      PREFIXES.any? { |prefix| database.start_with?("#{prefix}_") } && kept.none? { |pattern| pattern.match?(database) }
    end
  end

  # A new worktree has no test database, and bin/rails test won't make one. test_helper.rb calls this before Rails
  # checks the schema, which then loads it into the new database.
  def create_test_database
    ActiveRecord::Base.configurations.configs_for(env_name: "test").each do |config|
      ActiveRecord::Tasks::DatabaseTasks.create(config) unless exists?(config)
    end
  end

  # Whether config's database exists, without leaving a connection to it open. An open connection would stop Rails
  # dropping the test database to reload a changed schema.
  def exists?(config)
    adapter = config.adapter_class.new(config.configuration_hash)
    adapter.database_exists?
  ensure
    adapter&.disconnect!
  end
end
