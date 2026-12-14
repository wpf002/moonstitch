# App Privacy Answers

Answers for App Store Connect > App Privacy. They match `apps/ios/Moonstitch/Resources/PrivacyInfo.xcprivacy` and `docs/privacy-policy.md`; change all three together.

| Question                                                        | Answer                                                                                                 |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| Do you or your third-party partners collect data from this app? | Yes                                                                                                    |
| Used to track you?                                              | No, for every type                                                                                     |
| Linked to you?                                                  | No, for every type. There's no account; the install token isn't tied to a person                       |
| Third-party SDKs                                                | None that collect data. sherpa-onnx and ONNX Runtime run the voice model on the phone and send nothing |

## Data Types Collected

| Data type                         | Purpose           | Linked | Tracking | What it is                                                                                                                  |
| --------------------------------- | ----------------- | ------ | -------- | --------------------------------------------------------------------------------------------------------------------------- |
| User Content > Other User Content | App Functionality | No     | No       | Story settings (age, pronoun, setting, mood, length, interests, sidekick kind), the stories and pictures, and story reports |
| Purchases > Purchase History      | App Functionality | No     | No       | App Store transaction ID and end date for Plus                                                                              |
| Identifiers > User ID             | App Functionality | No     | No       | Random install token (only its hash is stored)                                                                              |

## Not Collected

Contact info, health, financial info, location, sensitive info, contacts, browsing history, search history, usage data, diagnostics, photos or videos, audio, gameplay content, customer support data, device ID (advertising identifier).

## Required Reason APIs

| API            | Reason                     | Where                                   |
| -------------- | -------------------------- | --------------------------------------- |
| `UserDefaults` | CA92.1, app's own settings | `Narrator.swift` saves the chosen voice |
