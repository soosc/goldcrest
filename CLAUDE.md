# CLAUDE.md

## Run Ruby in Docker

Never run `ruby`, `bundle`, `bin/rails`, `rake` or any other Ruby tooling on the host, and don't install Ruby there.
Run everything except tests through the `app` service in `compose.yml`, which installs gems on first use and starts
Postgres:

```sh
docker compose run --rm app bin/rails db:migrate
```

Swap `bin/rails db:migrate` for any other command (`bin/rubocop`, `bin/rails console`).
`docker compose up -d --wait` serves the app on http://localhost:3000, with Postgres on port 5433. The `ruby` image in
`compose.yml` must match `.ruby-version` and the Dockerfile's `ARG RUBY_VERSION`. `bin/ci` checks all three with
`script/check-ruby-version`. Dependabot only bumps the compose image, so on its Ruby PR, set the other two to match.

Every checkout shares the one Postgres container, but each git worktree has its own development database, named after
the worktree (`goldcrest_development_<worktree>`), so migrations stay on their branch until it merges. `docker compose up`
or `bin/rails db:prepare` creates it. After worktrees are removed, run `docker compose run --rm app bin/rails db:prune_worktrees`
from the main checkout to drop their databases.

## Running tests

Run tests only with `script/test-in-containers`, never through compose's `app` service or against its Postgres. Each
run gets its own network, Postgres and ruby container, named `goldcrest-test-<time>-<random>`, and removes them
when it ends, pass or fail:

```sh
script/test-in-containers                             # bin/rails test
script/test-in-containers bin/rails test test/models  # some of them
```

Each run writes SimpleCov's report to `coverage/index.html`. `bin/ci` also checks it against the floors in
`test/test_helper.rb`. Add tests with new code so coverage doesn't drop, and raise the floors when it has grown.

If a run is interrupted, find what it left behind with `docker ps -a --filter name=goldcrest-test-` and
`docker network ls --filter name=goldcrest-test-`, and remove it.

## Before committing

Run `script/test-in-containers bin/ci` before every commit and fix what it finds. It runs the style checks, security
audits, tests and seeds. GitHub Actions runs it again, on GitHub-hosted runners, for every pull request and every push
to `master`.

GitHub Actions also scans the whole Git history for secrets with Betterleaks on every branch push, including branches
without a pull request, and `bin/ci` there waits for it to pass. It runs only in CI, with redacted output and no network
access, so don't add local scanner hooks. A real secret it finds must be rotated, even if a later commit deleted it.
Exceptions in `.betterleaks.toml` are for reviewed test data only, scoped by rule, path and exact value.

## Environments

Development, test, staging and production all use PostgreSQL (`config/database.yml`). Staging runs like production
(`config/environments/staging.rb` loads production's settings) against databases of its own, and is deployed with
`RAILS_ENV=staging`.

## Bugs and features

Bugs and feature requests live in GitHub issues on `soosc/goldcrest`. Search them with `gh issue list --search` before
filing one, so you don't make a duplicate. Don't keep a local list or a TODO file. Issues are public, so leave secrets,
credentials and customer data out of them.

## Secrets

Secrets come from the environment: `SECRET_KEY_BASE`, the database password and the OpenRouter key. Never
commit Rails credentials. Git ignores `config/credentials.yml.enc`, so a self-hosted server that uses credentials
keeps them on that machine. The README's Configuration section lists every setting.

## Code quality

Build to the rules in `docs/code-quality.md`, which sorts findings into blocker, medium and low. `bin/ci` runs the
automated part, and a review of the diff covers the rest. Before opening a pull request, run `/code-quality`
(`.claude/skills/code-quality`), which does both and reports the findings by level. This app's own cops are in `script/quality/cops/`, with their
levels in `.code-quality.yml`. When a change needs to break a rule, update the rule in the same PR.
