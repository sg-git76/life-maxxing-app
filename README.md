# Life-Maxxing

A personal iPhone planner. It has a day and week calendar with task reminders, and monthly and yearly goals with a "why" video and proof of progress.

A push builds only the app. To run the tests as well, open **Actions › Build IPA › Run workflow**.

- `LifeMaxxing`: the app's screens.
- `PlannerCore`: the rules (pace, repeats, reminders, calendar layout) and the saved data, with their tests.
- `LifeMaxxingUITests`: tests that tap and drag in a simulated iPhone.

Needs iOS 18 or later. Uses no server and no paid Apple Developer account.

## Set up Windows once

1. Uninstall the Microsoft Store versions of iTunes and iCloud, then install the versions from Apple's website.
2. Install Sideloadly from [sideloadly.io](https://sideloadly.io).
3. Connect the iPhone by USB and tap **Trust**.

## Install or update

1. On GitHub, open **Actions**, then the latest **Build IPA** run with a green tick. Download `LifeMaxxing-<number>` and unzip it.
2. Drop `LifeMaxxing.ipa` into Sideloadly and enter your Apple ID. Type it only into Sideloadly.
3. Set the custom bundle ID to `com.lifemaxxing.planner`.
4. Leave automatic refresh **off** for now. Test 3 needs the signature to run out.
5. Press **Start**.
6. First time only: turn on **Settings › Privacy & Security › Developer Mode** and restart. Then trust your Apple ID in **Settings › General › VPN & Device Management**.

**Never delete the app to update it.** Install over it with the same Apple ID and bundle ID, or your data is lost.

## Install tests

These are in the app under **Settings**.

| Test | Do this | Pass |
|---|---|---|
| 1. Data survives | Save a note, then install the same IPA again over the app | The note is still there |
| 2. Reminder arrives | Tap **Remind me in 1 minute**, close the app, lock the phone | The reminder appears |
| 3. Expiry | Tap **Remind me 1 hour after it ends** and leave the app alone until then | Note whether the reminder arrives and whether the app opens |
| 4. Recovery | After test 3, install over the app again | It opens and the note is still there |

Test 3 has no wrong result. It tells us whether reminders keep working after the signature ends. After test 4, turn on automatic refresh in Sideloadly.

If you reinstall before the signature ends, the end date moves. Tap the test 3 button again after your last install.
