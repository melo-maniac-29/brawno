# fit-app

A free, open-source workout log for Android. It works without internet or an account.

## Status

Early work. The app opens with its three tabs; logging is not built yet.

## Build

You need Flutter 3.50 or newer, the Android SDK (API 36) with the NDK, JDK 17 or newer and Rust (rustup).
The app runs on Android 12 or newer.

```sh
flutter test
flutter build apk --debug --target-platform android-arm64
```

After changing `rust/src/api/`, run `flutter_rust_bridge_codegen generate` (version 2.13.0).

## Credits

- 3D exercises and the Android player:
  [cihataykas/talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises), MIT.
- Font: Hanken Grotesk, SIL Open Font License (`assets/fonts/OFL.txt`).

## Licence

MIT, see [LICENSE](LICENSE).
