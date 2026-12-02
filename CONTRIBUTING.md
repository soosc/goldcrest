# Contributing

Thanks for helping with Goldcrest. This is the server; the macOS app is in
[goldcrest-desktop](https://github.com/soosc/goldcrest-desktop).

## Before you start

Search the [issues](https://github.com/soosc/goldcrest/issues) first, so you don't duplicate a report or someone's
work. For anything bigger than a small fix, open an issue describing the change before writing it, so we can agree on
the approach. Report security problems privately, as [SECURITY.md](SECURITY.md) describes, not in an issue.

## Setting up

You need Docker and nothing else: Ruby and Postgres run in containers.

```sh
docker compose up -d --wait   # the app on http://localhost:3000
docker compose run --rm app bin/rails console   # or any other command
```

Transcribing and summarizing real recordings needs `OPENAI_API_KEY` and `ANTHROPIC_API_KEY`, in your shell or a
`.env` file (git ignores it). The tests don't: they never call OpenAI or Anthropic.

## Making a change

- Keep a pull request to one change, with tests for new behavior and a test that would have caught any bug you fix.
- Follow the rules in [docs/code-quality.md](docs/code-quality.md). They cover authorization, input, secrets,
  migrations and tests, and what counts as a blocker.
- Run everything CI runs before you push:

  ```sh
  script/test-in-containers bin/ci   # style, security audits, tests and seeds
  ```

  Each run gets its own throwaway Postgres, so it never touches your development database.
- A schema change needs its migration and the updated `db/schema.rb` in the same pull request, and the migration has to
  work on existing data.

GitHub Actions runs the same checks, plus a scan of the Git history for secrets, on every pull request. A maintainer
reviews the change against `docs/code-quality.md` before it's merged.

## License

Goldcrest is licensed under the [GNU AGPL-3.0](LICENSE). By sending a pull request, you agree that your contribution is
licensed under it too.
