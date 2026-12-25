# Security policy

ReefVista is a hobby project maintained by one person in their spare time. It stores the water values of an aquarium, no payment or
identity data. Reports about security problems are welcome all the same.

## Reporting a vulnerability

**Please do not open a public issue, discussion or pull request for it.** Report it privately instead:

- [Report a vulnerability](https://github.com/reefvista/reefvista/security/advisories/new) on GitHub (needs a GitHub account), or
- by email to contact@reefvista.com.

English, German and Italian are fine. Helpful are the version (Settings → Data), the kind of installation (Docker, Home Assistant, Linux
or macOS archive), the steps to reproduce it and what someone could do with it. Please use invented values, and leave out passwords,
keys, addresses and your database.

You get an answer as soon as time allows; there is no guaranteed response time and no reward. If the problem is confirmed, it is
corrected in a new version and then published, with your name if you like. Please keep it to yourself until then.

## Supported versions

Only the newest version gets corrections. During the beta that is the newest beta. Older versions are not corrected; please update.

## What belongs here

- the server with the web app, the Mac app and the Linux window in this repository
- the [Home Assistant app](https://github.com/reefvista/home-assistant-addon) and the
  [Home Assistant integration](https://github.com/reefvista/home-assistant-integration)
- the receiver of the voluntary usage statistics (`UsageStats/`)

Please test only on your own installation, not on the servers of other people or on reefvista.com.

Wrong values in a catalogue, a wrong dose or a wrong calculation is not a security problem but important:
[open an issue](https://github.com/reefvista/reefvista/issues/new/choose) for it.

## Running it safely

- Reach the server from the internet only through HTTPS ([installation guide](docs/installation.md), section 3.4).
- Keep the update check on or look at the [releases](https://github.com/reefvista/reefvista/releases) now and then.
- Every file of a release is signed; `reefserver verify` checks a downloaded one (installation guide).
