# Goldcrest

The self-hosted server for Goldcrest, an open-source meeting notetaker. The desktop app
([goldcrest-desktop](https://github.com/soosc/goldcrest-desktop)) records your meetings and uploads them here. The server
transcribes them and writes notes (a summary, decisions, action items and follow-ups) through
[OpenRouter](https://openrouter.ai), and keeps them. You run it yourself, so your recordings and notes stay on infrastructure you control.

## How a recording becomes notes

1. The desktop app uploads a meeting as two WAV tracks: your microphone ("You") and the meeting's audio ("Others").
2. `ProcessRecordingJob` cuts each track at pauses into pieces of 30 seconds or less, skips silent pieces, and sends
   each piece to OpenRouter's speech-to-text API. Each piece's start time becomes its timestamp in the transcript.
3. The notes model reads the timestamped transcript, plus any notes you took, and returns structured notes.
4. The meeting's page shows the notes and the transcript. The desktop app can fetch the same notes from the API.

A failed recording shows why it failed, with a button to try again.

## Running it locally

Ruby and Postgres run in Docker; nothing is installed on your machine.

```sh
export OPENROUTER_API_KEY=...  # or put it in a .env file, which git ignores
docker compose up -d --wait
```

Open http://localhost:3000 and create the server's first account, which is its admin. That first page only works until one account exists.
Then go to **API tokens**, make a token, and paste it and the server's address into the desktop app.

## People

The server's first account is its admin. An admin adds everyone else from **People**: enter their email address, and
the server shows a link to send them. The server doesn't send email, so pass the link on yourself. It lets them choose a
password, works once and lasts seven days. Everyone sees only their own meetings.

From the same page an admin can make or remove other admins, make a password link for someone who forgot theirs, and
remove someone along with their meetings. A server always keeps at least one admin, and an admin can't change or remove
their own account.

## Enterprise controls

### Single sign-on

Register a confidential OpenID Connect application with your identity provider. Use authorization code flow with
S256 PKCE, discovery, and RS256 ID tokens. Register your public Goldcrest URL followed by
`/auth/organization/callback` as the redirect URL. Set the following environment variables on the server
and restart it.

| Variable | Value |
| --- | --- |
| `OIDC_ISSUER` | Your organization's HTTPS issuer URL, including any tenant path. |
| `OIDC_CLIENT_ID` | The registered client ID. |
| `OIDC_CLIENT_SECRET` | The client secret. |
| `OIDC_CALLBACK_URL` | The registered HTTPS redirect URL. |

An admin creates the local account in **People** and uses **Link SSO** to enter the stable `sub` the provider
issues for that client. The user can then choose **Sign in with your organization** in the browser or in the
browser opened by the desktop app. The binding uses the issuer and subject. Password sign-in stays available.
Changing or removing an existing binding revokes the person's Goldcrest sessions, API tokens and approved device
requests. Remove the person in **People** to deprovision their local account.

### Recording retention and usage

Set **Days to keep recordings on the server** in **Settings** to enable daily cleanup at 03:15 UTC in production
and staging. Run the Solid Queue worker with `bin/jobs` or the in-Puma supervisor so it can run the cleanup.
It removes server recordings by upload date, including audio, transcripts and notes. Copies on a Mac are managed
on that device. Leave the field blank for indefinite retention.

The admin-only **Usage** page shows daily uploads, the number of people who uploaded, processing outcomes and
transcription locations for recordings still stored from the last 30 calendar days.

## Where meetings are transcribed

An admin chooses this on the **Settings** page, for everyone on the server:

- **On this server** (the default): the desktop app uploads the audio, and the server transcribes it through OpenRouter.
- **On each person's Mac**: the desktop app transcribes with its built-in Whisper model and uploads the transcript, so
  audio never goes to OpenRouter. Transcripts are less accurate, and the web page's upload form is turned off. A second
  setting decides whether the Mac uploads the audio as well; when it's off, the server turns audio away.

The desktop app reads both settings from `GET /api/v1/settings` before it uploads. Each recording remembers where it was
transcribed. A recording the server transcribed before the switch keeps its transcript when it's tried again, and its
audio isn't sent out again.

## Configuration

Set these in the environment, or in a `.env` file when running locally. A server can keep the provider settings in
its own Rails credentials instead (`bin/rails credentials:edit`). Git ignores the credentials files, so they stay on
that server.

| Setting | Credentials key | Environment variable | Default |
| --- | --- | --- | --- |
| Secret key base (production) | | `SECRET_KEY_BASE` | none; required. Generate one with `bin/rails secret` |
| Database host and port | | `DB_HOST`, `DB_PORT` | `127.0.0.1`, `5432` |
| Database password (production) | | `GOLDCREST_DATABASE_PASSWORD` | none; the user is `goldcrest` |
| OpenRouter API key | `openrouter.api_key` | `OPENROUTER_API_KEY` | none; required |
| Transcription model | `openrouter.transcription_model` | `OPENROUTER_TRANSCRIPTION_MODEL` | `openai/gpt-transcribe` |
| Notes model | `openrouter.notes_model` | `OPENROUTER_NOTES_MODEL` | `openai/gpt-6.2-sol` |

Models use OpenRouter's names, from [openrouter.ai/models](https://openrouter.ai/models). The notes model must support
structured outputs, and requests only go to providers that honor them. For more careful notes at about four times the
price, use `openai/gpt-6.2-astra`; `anthropic/claude-sonnet-5.5` costs the same as the default. Transcription models
are listed at [openrouter.ai/api/v1/audio/transcriptions/models](https://openrouter.ai/api/v1/audio/transcriptions/models).

OpenRouter doesn't keep prompts or answers unless you turn that on. To keep meetings away from providers that might
train on them, turn off those providers in your OpenRouter account's privacy settings, which apply to every request.
If OpenRouter runs out of credits, recordings fail with a message saying so; add credits and press **Try again**.

## Signing in from the desktop app

The desktop app connects without anyone copying a token, the way a TV app signs in (OAuth's device authorization grant,
RFC 8628):

1. The app calls `POST /api/v1/device_authorizations` with an optional `client_name`. It gets a secret `device_code`, a
   short `user_code` such as `BCDF-GHJK`, the `verification_url_complete` to open in the browser, `expires_in` (600
   seconds) and `interval` (5 seconds).
2. The app shows the code and opens the page. The person signs in, checks that the code matches, and approves.
3. Meanwhile the app calls `POST /api/v1/device_token` with its `device_code` every `interval` seconds. It gets `202`
   while waiting, then `201` with `api_token` and `email_address`, once. `403` means it was turned down, `410` that it
   expired or was already used, and `409` that the account already has as many API tokens as it may.

The token is named after the app and appears on the **API tokens** page, where it can be revoked like any other.

## API

Every request sends an API token as `Authorization: Bearer goldcrest_...`, except the two sign-in requests above.

| Request | What it does |
| --- | --- |
| `GET /api/v1/account` | Checks the token and returns the account's email address. |
| `GET /api/v1/settings` | Says where to transcribe (`transcription_location`: `server` or `desktop`) and whether to upload audio (`desktop_uploads_audio`). |
| `GET /api/v1/recordings?limit=25` | Lists the newest recordings, up to 100 at a time. |
| `GET /api/v1/recordings/:id` | Returns one recording's status, notes, action items and transcript. |
| `POST /api/v1/recordings` | Uploads a meeting as multipart form data (fields below). |

Upload fields:

- `microphone_audio` and/or `meeting_audio`: 16-bit mono PCM WAV, up to 600 MB each. Required when the server
  transcribes; optional or refused when Macs do, as `GET /api/v1/settings` says.
- `transcript_segments`: when Macs transcribe, the transcript as a JSON array of
  `{"speaker": "You" or "Others", "starts_at_ms", "ends_at_ms", "text"}`, up to 20,000 segments.
- `title`: optional. If you leave it out, the notes model names the meeting.
- `started_at`: optional, ISO 8601.
- `notes`: optional notes you took during the meeting.
- `draft_transcript`: optional. The desktop app's own on-device transcript.

The upload returns `201` with the recording. Its `status` goes from `uploaded` to `transcribing` (skipped when the Mac
transcribed it), then `summarizing`, then `ready` or `failed`. `transcribed_on` says which: `server` or `desktop`.

## Tests and checks

```sh
script/test-in-containers                 # the tests
script/test-in-containers bin/ci          # style, security audits, tests and seeds
```

Every test run writes a SimpleCov coverage report to `coverage/index.html`. `bin/ci` fails if line or branch coverage
falls below the floors in `test/test_helper.rb`, and CI shows the totals on the run's summary page and keeps the report
as an artifact.

Tests never reach OpenRouter: they swap in fakes with `Recording.transcriber=` and `Recording.summarizer=`.
See `CLAUDE.md` for the project's conventions and `docs/code-quality.md` for its rules.

## Contributing and security

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to send a change. To report a vulnerability, follow
[SECURITY.md](SECURITY.md) instead of opening an issue.

## License

Goldcrest's server is licensed under the [GNU Affero General Public License v3.0](LICENSE). If you change it and let
other people use your version over a network, the license requires you to offer them its source code.
