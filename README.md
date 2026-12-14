# Moonstitch

A native iOS app that writes a new bedtime story every night with your kid as the hero, illustrates it, and reads it aloud. Kid names never leave the phone: the server writes stories with a `{{HERO}}` placeholder and the app fills in the name on-device.

## Status

API built and tested against Postgres (56 tests). iOS app builds and passes its unit tests (30) on the iOS 27 simulator. Live story writing (Claude) and cover illustration (gpt-image-2) verified end to end in the simulator. Not deployed.

## Stack

| Layer         | Choice                                                                                                                               |
| ------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| iOS app       | SwiftUI, SwiftData, Kokoro neural voice via sherpa-onnx v1.13.4 (on-device), AVSpeechSynthesizer + Personal Voice fallback (iOS 17+) |
| API           | Fastify 5, TypeScript (strict)                                                                                                       |
| Story model   | Claude via `@anthropic-ai/sdk` (writer + separate safety reviewer)                                                                   |
| Illustrations | OpenAI Images API (`gpt-image-2`), optional                                                                                          |
| ORM / DB      | Prisma 7 (driver adapter `@prisma/adapter-pg`) / Postgres                                                                            |
| Monorepo      | pnpm workspaces + Turborepo                                                                                                          |
| Hosting       | Railway                                                                                                                              |

No Next.js app: the iOS app is the only client.

## Local setup

```bash
git clone git@github.com:wpf002/moonstitch.git && cd moonstitch
corepack enable
pnpm install
cp .env.example .env          # then fill in ANTHROPIC_API_KEY (and OPENAI_API_KEY or set IMAGE_PROVIDER=none)
createdb moonstitch && createdb moonstitch_test
pnpm db:migrate
pnpm build
pnpm test
pnpm dev                      # API on http://localhost:3000
```

iOS app:

```bash
brew install xcodegen
cd apps/ios && ./scripts/fetch-voice-model.sh   # ~150 MB, SHA-256 checked, cached in ~/Library/Caches/moonstitch-voice
xcodegen generate
open Moonstitch.xcodeproj     # pick your team under Signing & Capabilities, run on a simulator
```

Debug builds talk to `http://localhost:3000`; Release builds use the URL in `apps/ios/Moonstitch/Config/Release.xcconfig`.

## Environment variables

| Name                        | Required                           | Where to get it                                                                                                                                                        |
| --------------------------- | ---------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `DATABASE_URL`              | Yes                                | Local Postgres, or `${{Postgres.DATABASE_URL}}` on Railway                                                                                                             |
| `TEST_DATABASE_URL`         | For tests                          | A second local database; tests truncate its tables                                                                                                                     |
| `ANTHROPIC_API_KEY`         | Yes in production                  | console.anthropic.com > API Keys                                                                                                                                       |
| `STORY_MODEL`               | No (`claude-sonnet-5-5`)           | Model that writes stories                                                                                                                                              |
| `SAFETY_MODEL`              | No (`claude-haiku-5-5`)            | Model that reviews each story                                                                                                                                          |
| `IMAGE_PROVIDER`            | No (`none`)                        | `openai` to draw pictures, `none` for text only                                                                                                                        |
| `OPENAI_API_KEY`            | If `IMAGE_PROVIDER=openai`         | platform.openai.com > API keys                                                                                                                                         |
| `OPENAI_IMAGE_MODEL`        | No (`gpt-image-2`)                 | OpenAI image model                                                                                                                                                     |
| `FREE_DAILY_STORIES`        | No (1)                             | Stories per free device per local day                                                                                                                                  |
| `PLUS_DAILY_STORIES`        | No (20)                            | Stories per Plus device per local day                                                                                                                                  |
| `GLOBAL_DAILY_STORY_CAP`    | No (500)                           | Hard cap across all devices per day (cost breaker)                                                                                                                     |
| `FREE_IMAGES_PER_STORY`     | No (1)                             | Free devices get the cover only; Plus gets every page                                                                                                                  |
| `FREE_LIBRARY_STORIES`      | No (7)                             | Stories a free device sees in its Library                                                                                                                              |
| `FREE_MAX_KIDS`             | No (1)                             | Kid profiles on a free device                                                                                                                                          |
| `PLUS_MAX_KIDS`             | No (4)                             | Kid profiles on a Plus device                                                                                                                                          |
| `STOREKIT_ENVIRONMENT`      | `production` in production         | `xcode` (default) trusts the simulator's StoreKit file unsigned; `production` checks Apple's signature and accepts Production and Sandbox                              |
| `APPLE_APP_ID`              | If `production` StoreKit           | App Store Connect > App Information > Apple ID                                                                                                                         |
| `APPLE_BUNDLE_ID`           | No (`com.fotiventures.moonstitch`) | Must match the app's bundle ID                                                                                                                                         |
| `SUBSCRIPTION_MAX_DEVICES`  | No (10)                            | Devices one App Store subscription can unlock                                                                                                                          |
| `APP_ATTEST`                | `production` in production         | `off` (default) lets the simulator and tests register without proof; `development` accepts debug builds on a device; `production` only App Store and TestFlight builds |
| `APPLE_TEAM_ID`             | If `APP_ATTEST` is on              | developer.apple.com > Membership > Team ID                                                                                                                             |
| `TRUST_PROXY`               | On Railway                         | `true` behind Railway's proxy so rate limits see real IPs                                                                                                              |
| `PORT`, `HOST`, `LOG_LEVEL` | No                                 | Defaults 3000, 0.0.0.0, info                                                                                                                                           |

## Project structure

```
apps/api            Fastify API: auth, story generation + safety checks, illustration queue
apps/api/test       Integration tests against real Postgres with a fake model
apps/ios            SwiftUI app (XcodeGen spec in project.yml)
packages/db         Prisma schema, migrations, client factory
packages/types      Shared zod request/response schemas and placeholder tokens
packages/config     Shared ESLint config
bootstrap.sh        Recreates the scaffold and installs pinned dependencies
railway.json        Railway build/start config for the API service
```

## API

All `/v1` routes except `POST /v1/devices` and `POST /v1/devices/challenge` need `Authorization: Bearer ms_...`.

| Route                           | What it does                                                                                                                                        |
| ------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `GET /health`                   | Checks the database                                                                                                                                 |
| `POST /v1/devices/challenge`    | One-time challenge for App Attest, valid 5 minutes (20/hour per IP)                                                                                 |
| `POST /v1/devices`              | Registers an install with `{ keyId, attestation, challenge }` from App Attest, returns its token (10/hour per IP). Each attested key registers once |
| `GET /v1/me`                    | Plan, tonight's quota and plan limits (send `X-Time-Zone`)                                                                                          |
| `POST /v1/stories`              | Writes, checks and saves a story; queues illustrations                                                                                              |
| `GET /v1/stories`               | Caller's stories, newest first, with cover URL                                                                                                      |
| `GET /v1/stories/:id`           | One story with page image status                                                                                                                    |
| `POST /v1/subscriptions/verify` | Checks a StoreKit 2 signed transaction and sets Plus; returns the same body as `/v1/me`                                                             |
| `POST /v1/stories/:id/report`   | Report a story (scary, unsafe, not_sleepy, other); hides it                                                                                         |
| `DELETE /v1/stories/:id`        | Deletes a story and its pictures                                                                                                                    |
| `GET /v1/images/:id`            | JPEG for one page (owner only)                                                                                                                      |

## How a story gets made

1. The app sends age, pronoun, theme, mood, length, up to five interests and an optional sidekick kind ("dog"). No names. Unknown fields are rejected.
2. Claude writes the story through a forced tool call, using `{{HERO}}` and `{{SIDEKICK}}` for names and describing each picture without names.
3. Deterministic checks: page count for the length, words per page for the age, placeholders present and no invented ones, no placeholders in picture prompts, blocked-word list, no URLs.
4. A second model reviews the text for anything unsafe at bedtime.
5. On a failed check the writer gets one retry with the reason. Two failures return 502 and don't count against the quota.
6. The story is saved and returned at once. Pictures are drawn one at a time in-process; the app polls until they're ready.

## Deploy

Railway project with two services: `Postgres` and `moonstitch-api` (this repo, root directory `/`).

1. Create the project and add Postgres.
2. Add a service from the GitHub repo. `railway.json` sets the build and start commands; migrations run on every start (`prisma migrate deploy`).
3. Set variables on `moonstitch-api`: `DATABASE_URL=${{Postgres.DATABASE_URL}}`, `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `IMAGE_PROVIDER=openai`, `TRUST_PROXY=true`, `NODE_ENV=production`, `STOREKIT_ENVIRONMENT=production`, `APPLE_APP_ID`, `APP_ATTEST=production`, `APPLE_TEAM_ID`.
4. Generate a domain, then put it in `apps/ios/Moonstitch/Config/Release.xcconfig`.

Deploy by pushing to `main`, or `railway up` from the repo root.

## Conventions

- Never send or store a child's name, photo or any identifying detail on the server. Names live in SwiftData on the phone.
- Any new free-text input must use the same plain-words rule as `interests` in `packages/types`, and must go into the prompt as data inside a tagged block.
- Change the schema with `pnpm db:migrate` (creates a migration). Never edit an applied migration.
- Tests run against a real database with `FakeWriter`/`FakeImages`. Don't mock Prisma.
- ESM everywhere: relative imports end in `.js`.
- The illustration queue is in-process. Pages left `PENDING` by a restart are re-queued on boot. Move to a worker if a second API instance is ever added.
- Images are stored in Postgres as `bytea` (about 100–200 KB each). Move to a Railway bucket before this gets real traffic.

## Known gaps

- Registration needs an App Attest attestation when `APP_ATTEST` is on, so tokens only come from the real app on a real device. One phone can still attest new keys after a reinstall; the per-IP limit and global daily cap bound that.
- Before the first TestFlight build, turn on the App Attest capability for the App ID and set `com.apple.developer.devicecheck.appattest-environment` to `production` in the app's entitlements.
- Plus renewals and refunds reach the server when the app next opens (`Transaction.updates`). App Store Server Notifications would update it without the app.
- Narration defaults to the bundled Kokoro voice (Bella), synthesized on the phone sentence by sentence. It adds about 150 MB to the app. Personal Voice ranks above it; system voices are the fallback if the model fails to load.
