# Moonstitch

Native iOS bedtime story app. Claude writes a new story each night with the kid as the hero, an image model illustrates it, and the phone reads it aloud. The kid's name never leaves the phone.

README.md has setup, env vars, the API table and deploy steps. This file is what a coding session needs on top of that.

## Commands

```bash
pnpm install
pnpm db:migrate          # prisma migrate dev against DATABASE_URL
pnpm build               # turbo: types -> db (prisma generate) -> api
pnpm typecheck
pnpm lint
pnpm test                # vitest integration tests, need TEST_DATABASE_URL
pnpm dev                 # API on :3000 with tsx watch, reads ../../.env

cd apps/ios && ./scripts/fetch-voice-model.sh   # sherpa-onnx + Kokoro model into apps/ios/Vendor (gitignored)
cd apps/ios && xcodegen generate     # makes Moonstitch.xcodeproj (gitignored)
xcrun simctl list devices available  # pick a simulator name
xcodebuild -project apps/ios/Moonstitch.xcodeproj -scheme Moonstitch \
  -destination 'platform=iOS Simulator,name=<name>' build test
```

## Layout

- `apps/api/src/app.ts`: every route, quota checks, error handler. `buildApp(deps)` takes the writer and image generator so tests inject fakes.
- `apps/api/src/story/`: `anthropic.ts` (prompts + forced tool calls), `checks.ts` (deterministic checks), `generate.ts` (write, check, review, one retry).
- `apps/api/src/images.ts`: OpenAI image generator and the in-process `Illustrator` queue.
- `apps/api/src/subscriptions.ts`: StoreKit verifiers (Apple root CA in `apps/api/certs`), plan period rules. Tests sign transactions with a throwaway chain from `test/app-store.ts`.
- `apps/api/src/attest.ts`: App Attest check for `POST /v1/devices` (`node-app-attest`); `APP_ATTEST=off` is the simulator and test bypass and config refuses it in production.
- `apps/api/src/auth.ts`: device tokens (`ms_` + 32 random bytes, only the SHA-256 is stored).
- `packages/types`: zod request schema and the `{{HERO}}` / `{{SIDEKICK}}` tokens. Shared by API and tests.
- `packages/db`: Prisma 7 schema, migrations, `createPrisma()` with the pg driver adapter.
- `apps/ios/Moonstitch`: SwiftUI app. `API/APIClient.swift` (actor, Keychain token), `Story/Personalizer.swift` (fills names), `Story/Narrator.swift` (voice ranking, SSML pacing, sentence split, playback), `Story/NeuralVoice.swift` (Kokoro speakers, sherpa-onnx C API, AVAudioEngine clip player), `Story/MoonPhase.swift`, `Store/PlusStore.swift` (StoreKit 2; `apps/ios/Moonstitch.storekit` drives the simulator and tests), `Theme/` (palette, type, stitched components), `Views/` (`ParentalGate.swift` guards purchases and outside links; `PrivacyView` shows the bundled `docs/privacy-policy.md`). `Resources/PrivacyInfo.xcprivacy` must match `docs/app-privacy.md`.

## Rules

- No child name, photo or identifying detail goes to the server or into a prompt. Names live in SwiftData on the phone. `CreateStoryRequest` is `.strict()` so unknown fields are rejected. Keep it that way.
- Free text from parents (interests, sidekick kind) must pass the plain-words regex in `packages/types` and goes into prompts as JSON inside `<ingredients>` tags, never as instructions.
- Every story passes `checkDraft` and the model safety review before it's saved. Don't add a code path that skips either.
- Tests hit a real Postgres with `FakeWriter` / `FakeImages`. Don't mock Prisma. Don't weaken a test to make it pass.
- ESM everywhere. Relative TS imports end in `.js`.
- Schema changes go through `pnpm db:migrate`. Never edit an applied migration.
- iOS UI: Title Case on buttons, tabs and screen titles. Short, plain copy. Colors come from `Theme/Palette.swift` and the asset catalog (Night, Dusk, Lamp, Moon, Haze, Ember). Reformat existing space before adding new elements.
- Never launch the Google Chrome app (no `open -a`, no headless Chrome, no Playwright `channel: 'chrome'`). Check the API with curl and logs. If a page needs rendering, use Playwright's bundled Chromium headless.

## State as of the handoff (Dec 11, 2026)

Done and verified in a Linux sandbox:

- `pnpm install --frozen-lockfile`, build, typecheck, lint and all 23 API tests pass from a clean copy.
- The built server answered `/health`, `POST /v1/devices` and `/v1/me` against real Postgres.

Not verified yet. Do these first, in order:

1. **Migration.** `packages/db/prisma/migrations/20261211200000_init/migration.sql` was written by hand because the sandbox couldn't download Prisma's schema engine. Tests ran against it, so the columns match what the client uses. Run `pnpm db:migrate` on a fresh database. If Prisma wants to create a second migration, read its SQL: if it's only formatting or index-name noise, fold it into the init migration (nothing has been deployed); if it's a real difference, fix the init migration to match the schema.
2. **iOS compile.** The Swift has never been built. Run `xcodegen generate`, then `xcodebuild ... build test` on a simulator. Fix errors without changing behavior. `MoonstitchTests/PersonalizerTests.swift` must pass.
3. **Live story.** Put a real `ANTHROPIC_API_KEY` in `.env`, run `pnpm dev`, then:
   ```bash
   T=$(curl -s -XPOST localhost:3000/v1/devices | jq -r .token)
   curl -s -XPOST localhost:3000/v1/stories -H "authorization: Bearer $T" \
     -H 'content-type: application/json' \
     -d '{"ageYears":5,"pronoun":"she","theme":"space","mood":"calm","lengthMinutes":5,"interests":["rockets","cats"],"sidekickKind":"stuffed bunny"}' | jq
   ```
   Confirm the model IDs in `.env` are valid, the story uses `{{HERO}}`/`{{SIDEKICK}}`, reads well aloud, and winds down at the end. If the deterministic checks reject good stories (check the `story rejected` warning in the log), loosen the specific check that's misfiring rather than the whole gate.
4. **Illustrations.** Set `IMAGE_PROVIDER=openai` and `OPENAI_API_KEY`, create a story, poll `GET /v1/stories/:id` until page 0 is `READY`, and look at the JPEG.
5. **End to end.** Run the app in the simulator against `pnpm dev`: add a kid, write a story, see the name filled in, hear narration, see the cover arrive, find it in Library, delete it.

## Next features

`docs/roadmap.md` is the ordered feature list. Rules that still apply to it: never trust a plan sent by the client (verify the StoreKit transaction on the server), and App Attest guards `POST /v1/devices`. Deploy (README > Deploy) and moving images from Postgres `bytea` to a bucket wait until launch.
