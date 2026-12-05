# Code quality

How to build Goldcrest so it stays secure and keeps working, and how changes are checked against that. Run
`script/test-in-containers bin/ci` before you open a pull request. GitHub Actions runs the same checks on every pull
request.

If a rule here is wrong, change it in the same PR as the code that shows why. If a finding is wrong, say so on the PR.
As the app grows its own conventions (how records are scoped to their owner, which finders are safe, what the API
promises), write them down here so the review can hold changes to them.

## Severity

Every finding gets one of three levels.

- **Blocker**: don't merge. `master` must always be deployable and safe. Examples: a way to read or change another
  user's data, a leaked secret or token, injection, failing tests, a migration that fails on existing data, a change
  that stops the app from booting.
- **Medium**: fix in this PR unless there's a stated reason not to. It's a real bug or weakness, though it needs
  particular conditions or isn't exploitable yet. Examples: a missing length limit, a race on shared state, new behavior
  without tests, a JSON shape change that breaks API clients, a validation the database doesn't back up.
- **Low**: worth doing, fine to merge without. Examples: duplication, a misleading name, a stale comment or README
  line, a missing index on a small table.

Between two levels, pick the lower one and explain why it could be higher. A finding names the file and line, what goes
wrong and when, and the fix.

## Rules

The level after each rule is its default. A finding can be raised or lowered when the details warrant it.

### Tenancy and authorization

- Every query for user-owned data starts from its owner (`Current.user.posts`), never `Post.find` with an id from the
  request. **Blocker**
- Nested records load through their parent (`@post.comments.find(params[:id])`), never by id alone. **Blocker**
- Controllers require a session by default. `allow_unauthenticated_access` is only for signing in and public pages,
  with `only:` and a comment saying why. **Blocker** if it exposes user data, otherwise **medium**.
- Machine clients (an API, webhooks) authenticate with tokens, never cookies. **Blocker**
- Accounts that are suspended or deleted can't authenticate through any path: sessions and tokens are looked up through
  scopes that exclude them. **Blocker**
- Sign-in through an outside provider matches on provider and uid, never on email address. **Blocker**

### Input

- Web controllers take params with `params.expect`, an API with an explicit `permit`. Never `permit!` or
  `to_unsafe_h`, and never pass raw `params` to a model. **Blocker**
- Limits live in model validations, so every way into the app gets them: every user-written string has a maximum
  length and every array a maximum size. **Medium**
- Every record a user can create has a cap in a model validation, checked under a lock on the parent's row so
  concurrent creates can't overshoot it. **Medium**
- Numbers from params go through `Integer(value, exception: false)` and get clamped. **Medium**
- URLs that are stored and rendered as links must be validated as http(s), or they can carry `javascript:`. **Blocker**
  for user input.
- Endpoints that authenticate, create records or call out to other services have a `rate_limit`. **Medium**

### Output

- No `html_safe`, `raw` or `<%==` on anything a user or a provider supplied. **Blocker**
- What users write is shown as plain text unless the feature needs formatting, and then only through a sanitizer.
  **Medium**
- JSON is built from named attributes (`record.slice(...)`, `to_h`), never by serializing a whole record, which would
  ship columns like `token_digest`. **Blocker** if it exposes a secret, otherwise **medium**.
- Error messages say what to do next and don't include stack traces, SQL or other users' data. **Medium**

### Queries

- No string interpolation in SQL: use placeholders, and `sanitize_sql_like` for `LIKE` patterns. **Blocker**
- Lists that render associations preload them, and list endpoints take a bounded `limit`. **Medium**

### Secrets and tokens

- No secrets in git, including Rails credentials, which git ignores. Secrets come from the environment the app is
  deployed to. A self-hosted server can keep the OpenRouter key in its own Rails credentials instead;
  `config/initializers/meeting_providers.rb` reads them once, from either. **Blocker**
- Tokens Goldcrest issues are stored as digests, looked up by digest and shown once. Tokens from another service that
  the server has to send back, such as a Google refresh token, are stored with `encrypts`. Neither kind goes in the
  flash, logs, URLs or JSON. **Blocker**
- New parameter names that carry secrets are added to `config/initializers/filter_parameter_logging.rb`. **Medium**

### Models

- Validations are backed by the database: `null: false` for required columns, a unique index for every uniqueness
  validation (which can race on its own), foreign keys on references. A reference that has to outlive the record it
  points to gets an index and a comment saying why there's no foreign key. **Medium**
- Use `normalizes` for whitespace and case rather than cleaning input in controllers. **Low**
- Use the bang methods (`save!`, `update!`, `destroy!`) unless the code handles a `false` return. An unchecked `save` or
  `update` is a silent failure. **Medium**
- `update_column`, `update_all`, `delete_all` and `insert_all` skip validations and callbacks. Use them only on purpose,
  with a comment saying why and a `rubocop:disable Rails/SkipsModelValidations`. **Medium**
- Read-modify-write on shared state runs under a lock or a unique index. **Medium**
- Every `has_many` says what happens on destroy (`dependent:`). **Medium**

### Migrations

- Each migration must work on existing data. Adding a `NOT NULL` column needs a default or a backfill first.
  **Blocker**
- `db/schema.rb` is updated in the same PR. **Blocker**
- Migrations are reversible: `change` with reversible steps, or `up` and `down`. **Medium**
- A deploy runs migrations while the old code still runs. A column the current code reads is dropped or renamed in two
  PRs: `ignored_columns` first, the migration after. **Medium**
- Foreign keys and the columns you filter or sort by have indexes. **Low**

### Tests

- New behavior has tests, and a bug fix has a test that would have caught it. **Medium**
- Anything touching auth, tenancy or tokens has a test proving another user's records can't be reached. **Medium**
- Tests use fixtures and never the network. **Low**

### Dependencies, config and CI

- Ruby's version moves in `.ruby-version`, the `Dockerfile` and `compose.yml` together. **Blocker**
- A new gem has to earn its place: maintained, needed, and not doing what Rails already does. **Medium**
- Workflows pin actions to a commit SHA, grant the fewest `permissions`, pass secrets and PR data through `env:` rather
  than `${{ }}` inside `run:`, and run on GitHub-hosted runners. Never a self-hosted runner: CI runs forks' pull
  requests, which would put outside code on that machine. **Blocker** for injection or a self-hosted runner,
  otherwise **medium**.

### Style

- RuboCop is the style guide: rails-omakase for formatting, plus the cops `.rubocop.yml` turns on to catch bugs and
  enforce these rules. Don't argue with it in review. If a cop is wrong for this app, change `.rubocop.yml` and say why
  there.
- Comments say why, not what. Keep PRs to one change.

## The automated part

`bin/ci` runs these tools, and any finding fails it. The levels say how serious each kind of finding is, which decides
whether an exception can be justified:

| Check | Blocker | Medium | Low |
| --- | --- | --- | --- |
| `bin/rails test` (eager-loaded, like production) | Any failure | | |
| Seeds | Any failure | | |
| Brakeman | High confidence | Medium confidence | Weak confidence |
| bundler-audit (gems) | Critical or high, insecure source | Medium, low or unrated | |
| `bin/importmap audit` (JavaScript) | Critical or high | Anything else | |
| RuboCop | `Security/` cops, `Rails/OutputSafety`, `Rails/NotNullColumn` | `Lint/` cops and the Rails cops for the medium rules above | Everything else |

Cops written for this app's own rules go in `script/quality/cops/`, are required in `.rubocop.yml`, and get their
level in `.code-quality.yml`, which can also change a default. `bin/ci` fails on any RuboCop offense, whatever its
level here.

A Brakeman warning that's been checked and is safe goes in `config/brakeman.ignore` with a note saying why
(`bin/brakeman -I`). A gem advisory that doesn't apply goes in `config/bundler-audit.yml`.

A review of the diff against this document then covers what the tools can't see: tenancy, logic, races, migrations,
missing tests.

### Review focus

Besides the rules above, reviews here look hard at what's listed below. Add what this app needs watching.

## Where it runs

`script/test-in-containers bin/ci` runs everything on your machine, in throwaway containers with their own Postgres.
GitHub Actions runs it for every pull request and every push to `master`, after the secret scan. Don't merge with a
blocker.
