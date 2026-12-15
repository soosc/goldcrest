# Goldcrest

The self-hosted server for Goldcrest, an open-source meeting notetaker. The desktop app
([goldcrest-desktop](https://github.com/soosc/goldcrest-desktop)) records your meetings and uploads them here. The server
transcribes them and writes notes (a summary, decisions, action items and follow-ups) through
[OpenRouter](https://openrouter.ai), and keeps them. You run it yourself, so your recordings and notes stay on infrastructure you control.

## How a recording becomes notes

1. The desktop app uploads a meeting as two WAV tracks: your microphone ("You") and the meeting's audio ("Others").
2. `ProcessRecordingJob` cuts each track at pauses into pieces of 30 seconds or less, skips silent pieces, and sends
   each piece to OpenRouter's speech-to-text API. Each piece's start time becomes its timestamp in the transcript.
3. The notes model reads the timestamped transcript, plus any notes you typed during the meeting, and returns structured
   notes.
4. The meeting's page shows the notes and the transcript. The desktop app can fetch the same notes from the API.

## Notes you type

What you type during a meeting shows what mattered to you, so the notes model builds on it. It keeps each line you
typed, in your order and in your words, and fills it in from the transcript. When the desktop app says when each line
was typed, the model knows which part of the conversation a note refers to. Anything important you didn't note comes
after your notes.

On the meeting's page your own words are in full color and what the model added is lighter, with a link to each part of
the transcript it drew on. **Edit** opens the notes as plain text: `#` starts a heading, `-` a point, and two spaces of
indent nest a point under the one above. A line you change or add becomes yours. **Write notes again** writes them
from the transcript and your typed notes again, replacing your edits. **What you typed** shows the notes as you typed them.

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

## Templates

A template sets the outline of a meeting's notes: one section per line, with optional guidance after a colon, such as
`Problems: what's hard for them now, in their own words`. The notes model writes each section from the transcript,
and puts what you typed under the section it fits. With a template, a meeting gets these notes even if you typed
nothing.

Goldcrest has built-in templates for one-on-ones, standups, customer calls, job interviews and planning. On
**Templates**, anyone can save their own and choose the one their meetings use unless they pick another; an admin can
also save templates for everyone on the server. Pick a template when you upload, or write a meeting's notes again with a
different one. Each meeting keeps a copy of its template, so editing or deleting a template doesn't change the meetings
written with it.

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

### Google Calendar

People can connect their Google Calendar on the server's **Calendar** page, so the desktop app knows which meeting
they're recording, with its title and who was invited, even when the Mac's Calendar app doesn't have their Google
account. Goldcrest reads events on their primary calendar with the read-only events scope, and nothing else.

In the Google Cloud console, for the project your organization uses:

1. Turn on the **Google Calendar API**.
2. On the **OAuth consent screen**, choose **Internal** for a Google Workspace organization, so only its accounts
   can connect and Google doesn't need to verify the app. Add the `openid`, `email` and
   `https://www.googleapis.com/auth/calendar.events.readonly` scopes.
3. Create an **OAuth client ID** of type **Web application**, with your public Goldcrest URL followed by
   `/auth/google/callback` as an authorized redirect URI.

Set these on the server and restart it. The **Calendar** page and its menu item appear once they're set.

| Variable | Value |
| --- | --- |
| `GOOGLE_CLIENT_ID` | The OAuth client ID. |
| `GOOGLE_CLIENT_SECRET` | The client secret. |
| `GOOGLE_CALLBACK_URL` | The registered HTTPS redirect URI. |
| `GOOGLE_WORKSPACE_DOMAIN` | Optional. Only accounts in this Workspace domain, like `example.com`, can connect. |

The server keeps each person's refresh token encrypted with Active Record encryption, under keys derived from
`SECRET_KEY_BASE`. To keep them under keys of their own, set `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`,
`ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` and `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` (generate them with
`bin/rails db:encryption:init`) before anyone connects; changing the keys later means everyone connects again.
Disconnecting on the **Calendar** page deletes the token. If someone removes Goldcrest's access in their Google
account, the server forgets the token the next time the desktop app asks for events.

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
| Single sign-on | | `OIDC_ISSUER`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`, `OIDC_CALLBACK_URL` | off; see [Single sign-on](#single-sign-on) |
| Google Calendar | | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_CALLBACK_URL`, `GOOGLE_WORKSPACE_DOMAIN` | off; see [Google Calendar](#google-calendar) |
| Encryption keys for stored tokens | | `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | derived from `SECRET_KEY_BASE` |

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
| `GET /api/v1/templates` | Lists the templates the account can use, each with a `key`, `name`, `kind` (`built_in`, `server` or `personal`) and `sections` (`heading` and `guidance`), and says which is the `default`. |
| `GET /api/v1/recordings?limit=25` | Lists the newest recordings, up to 100 at a time. |
| `GET /api/v1/recordings/:id` | Returns one recording's status, notes, action items and transcript. `template_name` is the template its notes follow; `notes` is what was typed; `enhanced_notes` is the notes written around it, as blocks with `style` (`heading`, `point` or `paragraph`), `depth` (0–2), `text`, `from_notes` (whether the words are the person's own) and `transcript_at_ms` (the moments it draws on). |
| `POST /api/v1/recordings` | Uploads a meeting as multipart form data (fields below). |
| `POST /api/v1/meeting_brief` | Finds up to five recent meetings for pre-meeting preparation. |
| `GET /api/v1/calendar_events?from=&until=` | Lists the timed events on the person's connected Google Calendar between two times in seconds since 1970 (by default from 12 hours ago to a day ahead, at most 7 days), each with `title`, `starts_at`, `ends_at`, `agenda` and `attendees` (`name` and `current_user`). `connected` is false when no calendar is connected or its access ended. |

The brief endpoint takes a JSON object with a `title` and optional `attendee_names` containing the upcoming
meeting's guests. It returns short summaries and open action items from the signed-in user's completed meetings
in the last 90 days. It matches guest display names when available and the meeting title otherwise.

Upload fields:

- `microphone_audio` and/or `meeting_audio`: 16-bit mono PCM WAV, up to 600 MB each. Required when the server
  transcribes; optional or refused when Macs do, as `GET /api/v1/settings` says.
- `transcript_segments`: when Macs transcribe, the transcript as a JSON array of
  `{"speaker": "You" or "Others", "starts_at_ms", "ends_at_ms", "text"}`, up to 20,000 segments.
- `title`: optional. If you leave it out, the notes model names the meeting.
- `calendar_attendees`: optional JSON array of up to 100 objects with `name` (a display name or null) and
  `current_user` (a boolean). The recording detail returns the known display names. Transcript entries keep their
  `speaker` track and return a `speaker_label` for display. If the calendar identifies the local account, its name
  labels the microphone, marked “(you)”. A two-person invite can suggest a name for the remote track, marked “(invited)”.
- `started_at`: optional, ISO 8601.
- `template`: optional, a template's `key` from `GET /api/v1/templates`, or empty for none. Left out, the account's
  default template is used.
- `notes`: optional notes you typed during the meeting.
- `notes_typed_at_ms`: optional, a JSON array with one entry for each line of `notes` (split at `\n`): the milliseconds
  into the meeting when that line was typed, or `null` when it isn't known.
- `draft_transcript`: optional. The desktop app's own on-device transcript.

The upload returns `201` with the recording. Its `status` goes from `uploaded` to `transcribing` (skipped when the Mac
transcribed it), then `summarizing`, then `ready` or `failed`. `transcribed_on` says which: `server` or `desktop`.

## Connecting AI tools (MCP)

The server is also a [Model Context Protocol](https://modelcontextprotocol.io) server at `/mcp`, so AI tools such as
Claude, ChatGPT and Cursor can read your meetings. Add the address, like `https://notes.example.com/mcp`, as a custom
connector in the tool. It opens Goldcrest in your browser: sign in, check where it will send you back to, and click
**Allow**. In Claude Code:

```sh
claude mcp add --transport http goldcrest https://notes.example.com/mcp
```

Tools that can't sign in can use an API token from the **API tokens** page instead, sent as a Bearer token:

```sh
claude mcp add --transport http goldcrest https://notes.example.com/mcp --header "Authorization: Bearer goldcrest_..."
```

Signing in follows the [MCP authorization spec](https://modelcontextprotocol.io/specification/2025-11-25/basic/authorization).
Goldcrest is its own OAuth authorization server:

- **Discovery.** Protected resource metadata at `/.well-known/oauth-protected-resource/mcp`, and authorization server
  metadata at `/.well-known/oauth-authorization-server`.
- **Identifying the tool.** A tool can use the https address of a
  [metadata document](https://datatracker.ietf.org/doc/html/draft-ietf-oauth-client-id-metadata-document-00) it
  publishes as its `client_id`. Goldcrest reads the document when someone opens the approval page, so the server needs
  to reach public sites on port 443, directly rather than through a proxy. It won't connect to private addresses or
  follow redirects. Tools without a document register themselves through dynamic client registration at
  `/oauth/register`.
- **Sign-in.** Authorization code with PKCE (S256) at `/oauth/authorize`.
- **Tokens.** `/oauth/token` and `/oauth/revoke`. Access tokens last an hour, and refresh tokens turn over each time
  they're used and run out after 90 days unused.

OAuth access tokens only work for MCP, not the desktop app's API. Each tool you approve is listed under **Connected
apps** on the **API tokens** page, where **Disconnect** ends its access at once.

The tools are read-only and only see the signed-in person's meetings:

| Tool | What it does |
| --- | --- |
| `list_meetings` | Lists meetings, newest first, optionally between two dates. |
| `search_meetings` | Searches titles, summaries, decisions, written-up notes, typed notes and transcripts, best matches first. Each meeting lists what matched: highlighted notes, note lines with the moments they cite, and transcript passages with the lines around them and a link to that moment. |
| `get_meeting` | Returns a meeting's summary, decisions, action items, follow-ups, written-up notes and typed notes, and its transcript if asked. |
| `get_transcript` | Returns part of a meeting's transcript, such as the minutes around a passage, a page at a time. |
| `list_action_items` | Lists action items, open ones by default, optionally for one owner. |

Searches use Postgres full-text search: words match in any order and form (“priced” finds “pricing”), and a query
can use “quoted phrases”, `OR` and `-word`. The AI tool does the reasoning; Goldcrest finds the passages and links to
them, so answers can cite the meeting and the moment.

It speaks MCP's streamable HTTP transport without sessions: each `POST /mcp` carries one JSON-RPC message and gets one
JSON answer.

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
