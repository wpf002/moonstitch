# Roadmap

Built from the product plan in `docs/market-research.md` (section 5). Ordered so each step can be built and tested locally before the next. Status: `done`, `next`, `later`.

## Launch (v1.0)

| #   | Feature                    | What ships                                                                                                                                                                                                                           | Status |
| --- | -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------ |
| 1   | Plan limits                | Free: 1 new story per night, cover picture only, 1 kid profile, last 7 stories in Library. Plus: 20 a day, every page illustrated, up to 4 kids, unlimited Library. Limits live on the server; the app reads them from `GET /v1/me`. | done   |
| 2   | Reliable generation        | Progress steps while writing, a client timeout with one retry, and a failed story never counts against the quota.                                                                                                                    | done   |
| 3   | Report Story and AI label  | Every story shows "Written by AI" and a Report button. Reports are stored server-side with a reason; the story is hidden on the reporting device.                                                                                    | done   |
| 4   | Offline library and resume | Opened stories and their pictures are saved on the phone, play with no network, and reopen on the last page read.                                                                                                                    | done   |
| 5   | Bedtime player             | Sleep timer, dimmed audio-only mode, lock-screen and Control Center play/pause.                                                                                                                                                      | done   |
| 6   | Plus subscription          | StoreKit 2: $7.99/mo or $49.99/yr with a 7-day trial, restore, Family Sharing. The server verifies the signed transaction and sets `Device.plan`; the client never sends a plan.                                                     | done   |
| 7   | Privacy and parental gate  | Privacy policy, `PrivacyInfo.xcprivacy`, App Privacy answers, a parental gate before purchase and outside links, no third-party analytics.                                                                                           | done   |
| 8   | App Attest                 | `POST /v1/devices` requires an App Attest assertion so free quotas can't be farmed.                                                                                                                                                  | done   |
| 9   | Tagline                    | "One story. One kid. Tonight." replaces wording close to Oscar Stories.                                                                                                                                                              | done   |

## After Launch

| Feature            | Notes                                                                          | Status |
| ------------------ | ------------------------------------------------------------------------------ | ------ |
| Series             | A recurring cast and world across nights (Plus).                               | later  |
| Read in Your Voice | Parent records a short sample; narration uses it on-device (Plus).             | later  |
| Gift subscription  | For grandparents.                                                              | later  |
| Name clearance     | Attorney opinion on MOONSWITCH before filing "Moonstitch" in classes 9 and 41. | later  |

## Not Building

Coins or credits, accounts and login, child photo upload, video stories, kid-typed prompts, AR, Android and web at launch. Reasons are in `docs/market-research.md` (Cut or Defer).
