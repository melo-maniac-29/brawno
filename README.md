<p align="center">
  <img src="docs/design/logo/readme.svg" width="104" alt="">
</p>

<h1 align="center">Brawno</h1>

<p align="center">
  <b>Know what to lift next, and how.</b><br>
  A free, open-source workout log for Android.
</p>

<p align="center">
  <a href="https://github.com/melo-maniac-29/brawno/actions/workflows/check.yml?query=branch%3Amain"><img src="https://github.com/melo-maniac-29/brawno/actions/workflows/check.yml/badge.svg?branch=main" alt="Checks on main"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-555" alt="MIT licence"></a>
</p>

<p align="center">
  <img src="assets/hero/welcome.webp" width="300" alt="A 3D figure pulls a bar down, the working back muscles in red">
</p>

## Why this one

- **It shows you how.** More than 600 exercises in 3D, with the working muscles and the common mistakes, also in the
  middle of a workout.
- **It asks for nothing.** No account, no ads, no tracking, nothing to pay.
- **It works without internet.** Only the 3D figures are downloaded, each once. Until then you see a small loop.
- **Your training is yours.** It stays on your phone. Take it with you as a [backup file](docs/backup-format.md) or a
  spreadsheet.

## What it does

- **Your week.** Open the app and see what to train today.
- **Ready plans** for a gym, for dumbbells and for no equipment, or your own routines.
- **Fast logging.** Last time's numbers, a rest timer, and another exercise when the machine is taken.
- **Progress.** Records, history, body weight, and sets for each muscle.
- **Sharing.** Send a plan as a [file](docs/plan-format.md).

Brawno is not medical advice, and no coach has checked the ready plans.

## Install

**There is no release yet.** To hear of the first one, choose **Watch → Custom → Releases** at the top of this page. It
will be an `.apk` under [Releases](../../releases), for Android 12 or newer on a 64-bit ARM phone.

Until then you can build it yourself.

## Build

You need Flutter 3.50, Rust, JDK 17 or newer and the Android SDK (API 36) with the NDK.

```sh
git clone https://github.com/melo-maniac-29/brawno && cd brawno
flutter build apk --release --target-platform android-arm64
flutter install
```

Such a build is signed with your computer's own key, so a later release cannot update it. Make a backup before you
change over: **You → Settings → Backup**.

## Contribute

Bug reports and ideas are welcome in [Issues](../../issues), and so are changes: start with
[CONTRIBUTING.md](CONTRIBUTING.md). `./check` runs what GitHub runs for the app.

| | |
|---|---|
| [`lib/`](lib) | The screens, in Flutter |
| [`rust/`](rust) | The rules and the database, in Rust |
| [`service/`](service/README.md) | The online part, in Rust on Cloudflare. The first release does not use it |

[Privacy](PRIVACY.md) · [Security](SECURITY.md) · [Releasing](docs/releasing.md)

## Credits

- 3D exercises and their player: [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) by
  Mustafa Cihat Aykaş, MIT
- Gym machines: [gym3d](https://github.com/devteamdrew/gym3d) by devteamdrew, MIT
- Font: Hanken Grotesk, [OFL](assets/fonts/OFL.txt)

Everything else is listed in the app under **Settings → Licences**. Brawno itself is under the [MIT licence](LICENSE).
