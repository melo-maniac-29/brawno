<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/design/logo/word-on-dark.svg">
    <img src="docs/design/logo/word-on-light.svg" width="280" alt="Brawno">
  </picture>
</h1>

<p align="center">
  <b>For people who keep meaning to go to the gym.</b>
</p>

<p align="center">
  A workout app for Android, for your first day in a gym or your tenth year. No ads, nothing to pay.<br>
  At the gym or at home. Sign in with Google once, then it works without internet.
</p>

<p align="center">
  <a href="#get-it">Get it</a> ·
  <a href="https://brawno.pages.dev">Website</a> ·
  <a href="#build-it">Build it</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <img src="docs/design/app.png" width="820" alt="Four screens: today's workout on white, one set and the rest on black, and a workout done on orange">
</p>

## What you get

- **A plan for today.** Say where you train and on how many days, and pick a plan. From then on, open Brawno and it
  shows what to do today. You can also make your own.
- **Every exercise, shown.** 695 of them, done by a moving 3D figure. You see which muscles work, and the mistakes
  people often make.
- **Last time's numbers.** Tick off each set, and it times your rest. Is the machine taken? Swap the exercise.
- **All you have done.** Your best lifts, your body weight, and every workout so far.
- **Yours.** No ads, nothing to pay. Your training stays on your phone, and you can save it all to one file. It works
  without internet too: only the 3D figures are downloaded, the first time you look at one.

**What it does not do:** there is no iPhone version. No coach or doctor has checked the plans, and Brawno is not
medical advice: if something hurts, stop.

**With your account** you can also train with friends, in the same room or not, have a trainer, and keep a backup in your
own Google Drive. Nobody sees anything of your training until you choose to show it. Version 1.0.0 has none of this yet:
[where it stands](docs/status.md).

## Get it

For phones with Android 12 or newer.

1. On your phone, open the [newest release](../../releases/latest) and tap the file that ends in `.apk`.
2. Open it. The first time, Android asks whether your browser may install apps: allow it.
3. Tap **Install**.

Brawno does not update itself, and it does not tell you about a new version. To hear of one, choose
**Watch → Custom → Releases** at the top of this page. Install it the same way, over the old one: your training stays.

## Build it

[![Checks on main](https://github.com/melo-maniac-29/brawno/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/melo-maniac-29/brawno/actions/workflows/check.yml?query=branch%3Amain)

This source is ahead of the published version. You need Flutter 3.50, Rust, JDK 17 or newer and the Android SDK
(API 36) with the NDK.

```sh
git clone https://github.com/melo-maniac-29/brawno && cd brawno
./check                                                       # formatting, lints and every test
flutter build apk --release --target-platform android-arm64
flutter install
```

That build has no online part and asks for no sign-in; [this adds it](service/README.md#the-app-with-it).

Your own build is signed with your computer's key, so a later release cannot update it. Before you change over, make a
backup under **You → Settings → Backup**.

## Where things are

| | |
|---|---|
| [`lib/`](lib) | The screens, in Flutter: one folder for each part of the app |
| [`rust/`](rust) | The rules and the database, in Rust. The screens hold no rules of training |
| [`android/`](android) | What only Android can do: files, alerts, sign-in, Drive, messages |
| [`service/`](service/README.md) | The online part, in Rust on Cloudflare. Version 1.0.0 does not use it |
| [`assets/`](assets) | The ready plans, the exercises and their pictures |
| [`tool/`](tool) | Makes the pictures, the list of exercises and the licence page |
| [`test/`](test) | Tests of the screens. The rules' tests are in `rust/core/tests` |
| [`docs/`](docs/README.md) | Every document, with what each one answers |

## Help

Anyone can read the code, and help. Tell us what is wrong or missing in [Issues](../../issues), or
change it yourself: [CONTRIBUTING.md](CONTRIBUTING.md) says how, and [what is missing](docs/status.md#known-gaps) says
where. A security problem goes [here](SECURITY.md), not in an issue. What leaves the phone is in
[PRIVACY.md](PRIVACY.md).

## Thanks

- The 3D exercises and their player are from
  [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) by Mustafa Cihat Aykaş, MIT.
- The gym machines are from [gym3d](https://github.com/devteamdrew/gym3d) by devteamdrew, MIT.
- Nine stretches and easy moves and the low superman are our own, made on the same figures in [`tool/motions`](tool/motions).
- The font is Bricolage Grotesque, [OFL](assets/fonts/OFL.txt).

Everything else is listed in the app under **Settings → Licences**. Brawno itself has the [MIT licence](LICENSE).
