# AURA for iPhone

A native iPhone planner you can talk to. Tasks live on the phone and work offline. It can share tasks with AURA for Android through the same backend. Install steps are in [INSTALL.md](INSTALL.md).

| Folder | What it holds |
|---|---|
| `AuraCore` | The English command parser, conversation, recurrence, reminder times and planner. Tested against answers recorded from the Android app, so both understand the same sentences the same way. |
| `App/Data` | Storage (SwiftData), settings and the Keychain |
| `App/Services` | Reminders, voice, sync, the phone's calendars, chat |
| `App/UI` | SwiftUI screens |
| `UITests` | Uses the app on a simulated iPhone |

No keys belong in this repository. The AI key stays on the backend, and the sign-in token stays in the iPhone's Keychain.

## Limits

- iOS allows 64 waiting notifications per app. AURA plans the nearest ones and renews the list whenever it runs, so open it now and then.
- The phone's calendars are shown but not changed. Google Calendar appears if it is added to the iPhone's Calendar app.
- English only.

`swift test --package-path AuraCore` runs the logic tests on a Mac or Linux.
