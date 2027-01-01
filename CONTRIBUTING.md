# How we work on Brawno

Run `./check` before every commit. It checks formatting, lints and all tests. For the online service, run `service/check`. GitHub runs the same scripts on every pull request, for the parts it touches.

## Sending a change

- **A small fix:** just send it.
- **Anything a person would notice in the app, or a new dependency:** open an [issue](../../issues) first, so that you do no work in vain.
- **One change in one pull request.** Say what it changes for the person using the app, and how you know it works.
- **You answer for all of it**, also for what a tool wrote. Coding agents find their notes in [AGENTS.md](AGENTS.md).
- **Be kind.** This is one person's spare time, and yours.

[README.md](README.md#look-inside-or-help) says what you need to build it.

## Tests

- **A feature comes with tests for its rules and for the ways it can fail.** Coverage is information, not a target: write tests where a bug would hurt.
- **A bug fix comes with a test that fails without the fix.** See it fail, then pass.
- **Tests never use the internet or your real data.** They run on temporary files and local servers.
- **Never weaken a test to make it pass.** If the rule changed, say so in the commit.
- **Run everything before calling a change done**, not only the tests near it.

| What changed | Where its test goes |
|---|---|
| A workout, routine or history rule | `rust/core/tests/` |
| A call from the app into Rust | `test/store_test.dart` |
| A screen or shared widget | `test/`, in the folder named as in `lib/`, as a widget test, also with 200% text |
| The Android code | `android/app/src/test/`, run with `./gradlew testOnlineDebugUnitTest` in `android/` |
| The online service | `service/test/`, run by `service/check` (`./check` does not call it) |
| The 3D player, alerts, or being closed by the phone | On a real phone |

## Code

- **Rules live in `rust/core`.** Screens show data and send taps. The bridge in `rust/src/api` only passes calls on.
- **The core never reads the clock.** The time is passed in, so tests can use any time.
- **Every change to saved data is one transaction.** It happens fully or not at all.
- **Units are whole numbers:** grams, metres, seconds and milliseconds. Kilograms and pounds exist only on screen.
- **Files in `lib/src/rust` and `rust/src/frb_generated.rs` are generated.** Change `rust/src/api`, then run `flutter_rust_bridge_codegen generate`.
- **Knowledge goes in the repo**, in code, a test or a document, never only in someone's head.
- **Add a dependency only when it clearly beats a few lines of our own.**
  Its licence must allow shipping it in an MIT app, and its notice must be on the app's licence page: run
  `python3 tool/notices.py` after a Rust change, and update its list after an Android one.

## Words

Write for someone who has just joined a gym or bought two dumbbells, is 16 or 65, and has never read about training or software. This holds for the app, the plans, the README and release notes.

- **Say what the person gets, not what the product is.** "Remembers what you lifted", not "a workout log".
- **Name body parts, not gym words.** "Chest, shoulders and triceps", not "Push"; "Legs and glutes", not "Lower". Exercises keep their real names, and a plan's description may say once what it is also called.
- **A plan's title says who it is for and how often:** "New to the gym, 3 days", "No equipment, 3 days".
- **One word for each thing:** "times", not reps; "workout together", not team workout; "username", not handle;
  "lighter set" and "all you can".
- **Android only where it helps:** where you get the app, and in technical documents.
- **Short sentences you would say to a friend in the gym.** No hype, no emoji, no promise about results, nothing untrue, no other workout app's name.

## Saved data

People's training history must survive every update.

- After a release, never edit an existing migration in `rust/core/src/db.rs`. Add a new one.
- A new migration comes with a test that upgrades a file from the previous version with data in it.
- The app refuses a file made by a newer version instead of damaging it.
- An exercise that was once shipped keeps its id and stays in `assets/catalog.json`. Backups and shared plans name it.
