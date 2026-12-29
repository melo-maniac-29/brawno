<p align="center">
  <img src="docs/design/logo/readme.svg" width="120" alt="Brawno">
</p>

<h1 align="center">Brawno</h1>

<p align="center">
  Know what to lift next, and how.<br>
  A free, open-source workout log for Android. No account, no ads, works offline.
</p>

## What it does

- **Your week.** Today shows what to train.
- **Ready plans** for a gym, for dumbbells and for no equipment.
- **689 exercises in 3D**, with the working muscles and common mistakes. Add your own.
- **Fast logging.** Last time's numbers, a rest timer, kilograms or pounds.
- **Your progress.** Records, history, body weight and sets for each muscle.
- **Your data.** One backup file, and an export for a spreadsheet.

It is not medical advice, and no coach has checked the ready plans.

## Install

For Android 12 or newer, on a 64-bit ARM phone.

1. Open [Releases](../../releases) on your phone and download the `.apk`. The first one is coming soon.
2. Open the file, and allow your browser to install apps when Android asks.

To update, install the newer file over the old app. **Do not uninstall first: that deletes your data.**
Back up under **You → Settings → Backup**.

## Build

You need Flutter 3.50, Rust, JDK 17 and the Android SDK (API 36) with the NDK.

```sh
./check
flutter build apk --release --target-platform android-arm64
```

`lib/` is the app, `rust/` its core, and [`service/`](service/README.md) the online part, which the first release does
not use.

## More

[Privacy](PRIVACY.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) ·
[Plan files](docs/plan-format.md) · [Backup files](docs/backup-format.md) · [Releasing](docs/releasing.md)

## Credits

3D exercises and player: [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) by Mustafa
Cihat Aykaş, MIT. Gym machines: [gym3d](https://github.com/devteamdrew/gym3d) by devteamdrew, MIT. Font: Hanken
Grotesk, [OFL](assets/fonts/OFL.txt). Everything else is listed in the app under **Settings → Licences**.

[MIT licence](LICENSE)
