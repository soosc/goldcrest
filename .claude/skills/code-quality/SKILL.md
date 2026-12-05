---
name: code-quality
description: Check the current branch (or a PR) of a Rails app against its docs/code-quality.md. Runs the tests, seeds, Brakeman, bundler-audit, importmap audit and RuboCop in the app's Docker container, reviews the diff for security problems and future bugs, and reports findings as blocker, medium and low. Use when the user asks to run the code quality check, check or review their changes before a PR, or types /code-quality.
argument-hint: "[PR number | base ref]"
---

# Code quality check

<!-- A copy of the code-quality skill from soosc's rails-quality plugin, kept in this repository so everyone who clones
it has it. Change it here; it doesn't update itself. -->

Run the code quality check and report what it finds as **blocker**, **medium** and **low**. It only runs here, never in
GitHub Actions. The rules and levels are in the app's `docs/code-quality.md`. Report only; don't change any code unless
the user asks.

Arguments: `$ARGUMENTS`, optional.

- Empty: check the current branch against the default branch, including uncommitted and untracked changes.
- A PR number: check that PR's head commit.
- Anything else: a git ref to compare the current branch against instead.

This skill's files are in `${CLAUDE_SKILL_DIR}`, called SKILL_DIR below. If that placeholder wasn't filled in (the
path doesn't exist), use the absolute path of `.claude/skills/code-quality` in this repository.

## 0. Check the app can run it

Run everything from the repository root. The app needs:

- `docs/code-quality.md`, its rules. Without it, say the app has no rules for this check yet and stop.
- A compose file with an `app` service that runs the app with its gems and Postgres: `compose.dev.yml` if the app has
  one, otherwise `compose.yml`. An app has `compose.dev.yml` when its `compose.yml` is for deploying it. Ruby runs only
  in that container, never on the host. Without either file, say so and stop.
- If it has an executable `script/test-in-containers`, its tests run only in throwaway containers, so step 2 runs the
  tools through that script instead of the `app` service. The script must mount `$CODE_QUALITY_SCRIPTS` read-only at
  `/code-quality` and the checkout's `tmp/quality` writable (nurse-shark's does).

An optional `.code-quality.yml` gives the app's own RuboCop cops their level (see the comment on `load_config` in
`SKILL_DIR/scripts/tools.rb`).

## 1. Work out what's being checked

Find the default branch, then fetch it:

```sh
git symbolic-ref --short refs/remotes/origin/HEAD   # origin/master, say; if it fails:
gh repo view --json defaultBranchRef --jq .defaultBranchRef.name
git fetch -q origin <default branch>
```

- **Current branch**: the base is `origin/<default branch>` (or the ref given). The diff is
  `git diff $(git merge-base <base> HEAD)`, which covers committed and uncommitted changes to tracked files, plus every
  untracked file from `git ls-files --others --exclude-standard`, read whole.
- **PR number**: if `gh pr view <n> --json headRefName` names the current branch, treat it as the current branch.
  Otherwise don't switch the user's checkout. Fetch it into a temporary worktree in your scratchpad and run every
  later step from there, then remove the worktree at the end:

  ```sh
  git fetch -q origin pull/<n>/head
  git worktree add --detach <scratchpad>/pr-<n> FETCH_HEAD
  ```

  The diff is `gh pr diff <n>`.

  Then decide whether the PR's code may run here. The tools in step 2 install its gems, run its tests and seeds, and
  load any RuboCop cops it adds, so they execute whatever the PR contains. Check where its branch lives:

  ```sh
  gh api 'repos/{owner}/{repo}/pulls/<n>' --jq '[.head.repo.full_name, .base.repo.full_name, .user.login] | @tsv'
  ```

  - **Same repository** (head and base match): only someone with write access, or an app installed on the repo such as
    Renovate, can push that branch. Run everything.
  - **A fork, or a deleted head repository** (empty name): treat it as untrusted, even from a collaborator. Skip step 2
    and step 4's script, review the diff only (step 3), and report the findings yourself in step 4's format. Say the
    tools were skipped because the PR comes from a fork. Run them only if the user, having read the diff, says to.

If the diff is empty, say there's nothing to check and stop.

## 2. Run the tools

Skip this for an untrusted PR (step 1). The scripts live in this plugin, not the app, so mount them into the app
container read-only. Start this in the background, since it takes a minute or two, and do the review while it runs:

```sh
# The app has script/test-in-containers: a throwaway Postgres for this run, removed afterwards.
CODE_QUALITY_SCRIPTS="SKILL_DIR/scripts" script/test-in-containers ruby /code-quality/check
# The app has compose.dev.yml: a compose project of its own for this run, removed in step 4.
docker compose -f compose.dev.yml -p PROJECT run --rm -v "SKILL_DIR/scripts:/code-quality:ro" app ruby /code-quality/check
# Otherwise:
docker compose run --rm -v "SKILL_DIR/scripts:/code-quality:ro" app ruby /code-quality/check
```

For `compose.dev.yml`, PROJECT is a name you pick for this run, such as `code-quality-` and eight random hex digits.
Its Postgres is new, so the tests and seeds never touch a database that's in use. Use the same name in step 4.

It writes `tmp/quality/checks.json` and exits 0 whatever it finds. A non-zero exit means the check itself broke, for
example `bundle install` failed or Docker couldn't mount the folder: report that as a blocker and include the error.

## 3. Review the diff

Follow `SKILL_DIR/review.md` exactly. For an untrusted PR, read `docs/code-quality.md` from your own checkout, not the
PR's, which could have rewritten it. Once the tools finish, read `tmp/quality/checks.json` and drop any review finding
that repeats one of them.

Write your findings to `tmp/quality/review.json` in the shape `SKILL_DIR/review.schema.json` describes:

```json
{ "findings": [ { "severity": "medium", "title": "...", "file": "app/...", "line": 12, "detail": "..." } ] }
```

## 4. Report

```sh
docker compose run --rm --no-deps -v "SKILL_DIR/scripts:/code-quality:ro" app ruby /code-quality/report tmp/quality/checks.json tmp/quality/review.json
```

With `compose.dev.yml`, run it as `docker compose -f compose.dev.yml -p PROJECT run ...` with step 2's PROJECT. Then,
whether the check and the report worked or not, remove that project's containers and network. Leave out `-v`, so its
gem volume, which the file names outside the project, is kept for the next run:

```sh
docker compose -f compose.dev.yml -p PROJECT down
```

For an untrusted PR, skip the script and write the same report from `tmp/quality/review.json` yourself.

It prints markdown and exits 1 when there's a blocker. The user can't see command output, so pass the result on to
them: the counts on one line, then the findings grouped under **Blockers**, **Medium** and **Low**, each with its
`file:line`, what goes wrong and the fix. Leave out empty groups. Mention any notes, such as an audit that couldn't
reach the network.

End by saying whether it's safe to merge (no blockers) and offer to fix what was found, blockers first.
