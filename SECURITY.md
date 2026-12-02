# Security

## Reporting a vulnerability

Please don't open a public issue for a security problem. Report it privately through GitHub instead: open this
repository's **Security** tab and choose **Report a vulnerability**. Only the maintainers can see the report.

Say what's affected, how to reproduce it and what an attacker could do with it. We'll reply as soon as we can, keep you
posted while we work on a fix, and credit you in the advisory unless you'd rather we didn't.

## What to report

Anything that lets someone get past Goldcrest's protections, for example:

- reading or changing another account's recordings, notes or API tokens
- signing in, or using the API, without valid credentials
- leaking API tokens, transcripts or provider keys through logs, errors or responses
- injection, cross-site scripting or request forgery

Problems in how a particular server is deployed (TLS, firewalls, the host's Postgres) belong with whoever runs that
server. A vulnerability in a dependency belongs with that project, unless Goldcrest uses it in a way that makes things
worse.

## Supported versions

Goldcrest has no releases yet. Fixes land on `master`, so run the latest `master`.

The desktop app has its own policy in [goldcrest-desktop](https://github.com/soosc/goldcrest-desktop).
