# For coding agents

Read [CONTRIBUTING.md](CONTRIBUTING.md) first: it has the rules for tests, code and saved data. This file adds only
where things are, how to run them, and what goes wrong most easily here.

## Map

| Path | What it is |
|---|---|
| `lib/` | Flutter screens, one folder for each part of the app. `lib/ui` holds the shared widgets |
| `test/` | Their tests, in folders of the same names. What several use stands beside the folders |
| `rust/core` | Rules, SQLite, backup. Knows nothing of Flutter |
| `rust/plan` | Reads and checks plan files, for the app and the service |
| `rust/api` | The types of the service's requests and answers |
| `rust/src/api` | The bridge between `lib/` and `rust/core` |
| `android/` | The Android parts: files, alerts, sign-in, Drive, messages |
| `service/` | The online part, a Cloudflare Worker. Its [README](service/README.md) has the API and the limits |
| `assets/plans` | The ready plans. [docs/plan-format.md](docs/plan-format.md) has their rules |
| `docs/` | [What the app does](docs/features.md), [how it works](docs/how-it-works.md), [where it stands](docs/status.md) |
| `tool/` | Makes the pictures, the catalogue and the licence page |
| `rust_builder/` | Copied glue that builds Rust for Android. Leave it alone |

## Commands

```sh
./check                                                      # everything for the app
service/check                                                # everything for the service
cargo test --manifest-path rust/core/Cargo.toml --test weeks # one file of rules
cargo build --manifest-path rust/Cargo.toml                  # before flutter test, after any change in rust/
flutter test test/week/today_test.dart                            # one file of screens
(cd android && ./gradlew :app:testDebugUnitTest)             # Android code, after an app build; ./check does not
dart format --line-length 120 lib/week test/week/today_test.dart  # only what you touched
```

The Dart tests load the library that `cargo build` made. An old one gives errors that have nothing to do with your
change.

## What goes wrong most easily

- **Never change the application id**, `app.brawno`. Another id is another app, without people's data.
- **A migration that has run on anyone's data is frozen**, in the app and in the service. Use the
  [change-saved-data](.agents/skills/change-saved-data/SKILL.md) skill.
- **The 3D movements change only on purpose**, before a release, with the
  [update-movements](.agents/skills/update-movements/SKILL.md) skill.
- **Never edit or format `lib/src/rust` or `rust/src/frb_generated.rs`.** They are generated. `dart format lib` would
  format them too.
- **After changing a ready plan**, run `UPDATE_CARDS=1 cargo test` in `service/`: it rewrites
  `test/online/shipped_cards.json`.
- **Write the test first and see it fail.** A test that never failed proves nothing.
- **What the app sends anywhere is in [PRIVACY.md](PRIVACY.md).** A change to that changes the page in the same commit.
- **No secrets, addresses of real services or anyone's data** in code, tests, logs or commits. Examples use
  `example.com`.
- **Every word a person reads, plan names too, keeps to [Words](CONTRIBUTING.md#words).** Commits and documents are
  plain and short as well.
- **Do not push, tag, deploy or publish** unless the maintainer asked for exactly that.
- Private working notes go in `notes/`, which git ignores.

## Reviewing a change

Look for these, in this order, and say how to reproduce what you find:

1. Can it lose or change someone's training: a crash halfway, an update from an older version, a restored backup?
2. Does it hold without internet, with the app closed by the phone in the middle, and across a clock change?
3. Does it send, log or keep something it did not before?
4. Does a test fail without it?
5. Does the screen still work with text at 200% and with a screen reader?
6. Could it be smaller?
