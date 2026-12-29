# Brawno

A free, open-source workout log for Android. You need no account, and it works without internet.

<p>
  <img src="docs/pictures/today.webp" width="240" alt="Today: the week as seven blocks, the workout Pull and a Start button">
  <img src="docs/pictures/workout.webp" width="240" alt="A workout: sets with weight and reps, three done, and the rest timer">
  <img src="docs/pictures/exercise.webp" width="240" alt="The barbell squat: a 3D figure with the working muscles in red">
  <img src="docs/pictures/plan.webp" width="240" alt="A ready plan: push, pull and legs on three days of the week">
  <img src="docs/pictures/you.webp" width="240" alt="You: weeks in a row and sets for each muscle this week">
  <img src="docs/pictures/today-light.webp" width="240" alt="Today in the light theme">
</p>

## What it does

- Shows what to train today, from your week.
- Has ready plans for a gym, for dumbbells and without equipment, as whole weeks or single workouts.
- Logs your sets, shows what you did last time, and times your rest.
- Shows 689 exercises, with a moving 3D figure and common mistakes. You can add your own.
- Shows your history, your records, your body weight and the sets for each muscle.
- Lets you make routines and weeks, and share a plan as a file.
- Makes a backup file of everything, and exports your workouts for a spreadsheet.
- Has a dark and a light theme, and works in kilograms or pounds.

It is not medical advice, and no coach has checked the ready plans.

## Install

You need Android 12 or newer on a 64-bit ARM phone, which most phones from recent years are.

1. On your phone, open the [Releases](../../releases) page and download the newest `.apk` file.
2. Open the file. Android asks you to allow your browser or file app to install apps. Allow it.
3. Tap Install.

To check the download, compare its SHA-256 checksum with the `.sha256` file beside it.

## Update without losing your data

1. Make a backup first (see below).
2. Download the newer `.apk` and open it. Android installs it over the old app, and your data stays.

**Do not uninstall the app to update it. Uninstalling deletes your data.**

If Android refuses to install over the old app, the two were signed with different keys, for example because one
of them is a build you made yourself. Make a backup, uninstall, install the new one, and restore the backup.

## Backup

Open **You**, then **Settings**, then **Backup**, and tap **Back up now**. Send the file to a place that is not
this phone, and check that it arrived. On a new phone, choose to restore from a file.

Restoring replaces everything on the phone. The app keeps a copy of what was there, so you can put it back.

## Privacy

Your training stays on your phone. There are no ads and no tracking. The only thing the app fetches from the
internet is the 3D files of exercises, from GitHub (a few come inside the app). Details, and what Android itself may copy:
[PRIVACY.md](PRIVACY.md).

## Build it yourself

You need Flutter 3.50 or newer, the Android SDK (API 36) with the NDK, JDK 17 or newer and Rust (rustup).

```sh
./check
flutter build apk --release --target-platform android-arm64
```

`./check` runs every test. Without a signing key, a release build is signed with your computer's debug key and
is only for your own use. How releases are signed: [docs/releasing.md](docs/releasing.md).

## Contribute

Report a problem or suggest something in [Issues](../../issues). Before you change code, read
[CONTRIBUTING.md](CONTRIBUTING.md). Report a security problem privately: [SECURITY.md](SECURITY.md).

`service/` holds an online service for later releases. The first release is built without it and does not use it
([service/README.md](service/README.md)).

## Credits

- 3D exercises and the Android player:
  [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) by Mustafa Cihat Aykaş, MIT.
  Nine simple stretches, marching and flat walking are made with its motion tool ([tool/motions](tool/motions)).
- Gym machines and benches in 3D: [gym3d](https://github.com/devteamdrew/gym3d) by devteamdrew, MIT.
- Font: Hanken Grotesk, SIL Open Font License ([assets/fonts/OFL.txt](assets/fonts/OFL.txt)).
- The licences of all libraries are in the app, under **Settings**, **Licences**.

## Licence

MIT, see [LICENSE](LICENSE).
