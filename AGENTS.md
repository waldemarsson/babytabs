# Agent notes

## Public repository hygiene

This repository may be public. Anything committed — code, tests, fixtures, docs, screenshots, commit metadata, PR titles and bodies — can be read by anyone and stays in git history after it is deleted. Before every commit and PR, check that none of the following is in it:

- **Secrets:** API keys, tokens, passwords, connection strings, private keys, `.env` files. Read them from environment variables or user secrets; a committed template is `.env.example` with placeholder values only.
- **Apple signing:** Team IDs (`DEVELOPMENT_TEAM` stays `""` in every Xcode target — set your team locally and don't commit it; a `Local.xcconfig` override is gitignored), certificates and keys (`*.p12`, `*.p8`, `*.cer`), provisioning profiles (`*.mobileprovision`), CloudKit, App Store Connect or TestFlight credentials.
- **Personal domains and home infrastructure:** the owner's domains, NAS/Traefik/Tailscale hostnames, IP addresses or network layout. Use `example.com`, `example.test` or `example.internal` in code, tests and docs. Don't copy existing occurrences into new files.
- **Email addresses:** no personal or work addresses in code, tests or docs (use `@example.com`); commit as your GitHub `noreply` address.
- **Real family data:** no real baby or family names, birthdates or logged events in fixtures, seed data or screenshots — make them up.
- **Backups and exports:** no real SQLite databases (`*.db`, `*.sqlite*` and their `-wal`/`-shm` sidecars) or migration export dumps (`babytabs-export*.json`); all are gitignored. Name synthetic fixtures something else (`sample-backup.json`) so they can be committed.
- **Internal paths and URLs:** no URLs of internal tools (self-hosted trackers, agent sessions, the factory machine) and no machine-specific paths (`/Users/<name>/…`); use repo-relative paths.

## Subtree instructions

- **iOS (`ios/`):** [`ios/AGENTS.md`](ios/AGENTS.md) (imported by `ios/CLAUDE.md`) — test charter, formatting, and iOS gotchas.
- **Backend (`backend/`):** [`backend/CLAUDE.md`](backend/CLAUDE.md) → [`.github/instructions/dotnet-backend.instructions.md`](.github/instructions/dotnet-backend.instructions.md).
- **Frontend (`frontend/`):** [`frontend/CLAUDE.md`](frontend/CLAUDE.md) → [`.github/instructions/frontend.instructions.md`](.github/instructions/frontend.instructions.md).

## CI & linting

- `shellcheck` and `actionlint` aren't installed on the factory Mac; run them via Docker (`koalaman/shellcheck:stable`, `rhysd/actionlint:latest -no-color -ignore 'label "xcode-27" is unknown'`).
- Keep iOS PR CI to a single `xcode-27` job; GitHub's hosted pool abandoned most jobs (not acquired within 15 min) when a PR asked for three at once.
