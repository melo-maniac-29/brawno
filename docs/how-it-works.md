# How it works

## The layers

```
lib/            Flutter: screens and taps. No rules of training
  lib/src/rust  the generated bridge
rust/src/api    the bridge: passes calls on
rust/core       rules, SQLite, backup. Never reads the clock, knows nothing of Flutter
rust/plan       reads and checks plan files, for the app and the service
rust/api        the types of requests and answers, for the app's tests and the service
service/        the online part: a Cloudflare Worker in Rust
```

- **The phone is the truth.** Training is saved there first and works without anything else. The service holds only
  what somebody chose to show, send or do together.
- **The time is passed into the core.** So a test can stand at any time, and a wrong clock is a case like any other.
- **Whole numbers only:** grams, metres, seconds, milliseconds. Kilograms and pounds exist on the screen.
- **Android parts** are in `android/app/src/main/kotlin`; what only an online build has is in `src/online`, with an empty
  stand-in in `src/offline`, and messages through Google are in `src/push` and `src/nopush` the same way. A build
  without a service address contains no Google library and no word about the online part, and asks the service nothing.

## What is saved on the phone

One SQLite file. `rust/core/src/db.rs` holds the migrations in order; the file's version is their number. Each step
and its version are committed together. A file from a newer app is refused, not opened.

| Tables | What | In a backup |
|---|---|---|
| `exercises`, `routines`, `workouts`, `workout_exercises`, `workout_sets` | Training | yes |
| `weeks`, `week_days`, `day_changes` | Plans, and days changed once | yes |
| `body_weights`, `settings` | | yes |
| `workout_people` | Who a workout was trained with | yes |
| `outbox`, `published`, `counted` | Changes waiting to be sent, and what became of plans sent | no |
| `coach`, `coach_weights`, `coach_slots`, `coach_sent`, `coach_asks` | The client's side of having a trainer | no |
| `meets` | Planned workouts, as the service last gave them | no |

3D figures are downloaded the first time and kept. A few small files beside the database hold what is not training:
how a picture was last shared, the workout together one is in, the Drive backup's state and, for messages, the account
and the planned workouts last seen. The sign-in, with what is kept about the account, is encrypted; that the phone has signed in once, which is all it takes
to open the app without internet, is kept with it and is in no backup.

Before changing any of this, read [the skill for it](../.agents/skills/change-saved-data/SKILL.md).

## What the service keeps

| Where | What |
|---|---|
| D1, one database | Accounts, sessions, follows, blocks, published plans, reports, what profiles show, planned workouts, who coaches whom, where messages go |
| A Durable Object for each workout together | The running session. It ends by itself |
| A Durable Object for each client with a trainer | What the trainer may see. Emptied when coaching ends |

The database's migrations are in `service/migrations`: `0001` accounts and plans, `0002` team workouts, `0003` trainers,
`0004` what profiles show, `0005` planned workouts, `0006` messages, `0007` the weekly numbers of how many use it. A checksum guards those that have run. **Migrations are applied before the
Worker is deployed, and the Worker before the app is released.** The older Worker must be able to run on the newer database.

Two jobs run by themselves: one each day at 03:17 UTC deletes what has run out, one every five minutes empties the
stores of ended coaching.

## Rules for working together

They were learned from faults that reviews found. Each has a test.

- **A write carries an id made by the phone.** Sending it again changes nothing.
- **A change names the version it was made on.** If the service has a newer one it answers `changed`, and the person is
  told. A phone never overwrites silently what another one did.
- **What takes away comes first.** "Nobody", blocking, removing and ending are sent alone, before anything that shows
  more, and no daily limit stops them. A late request can take away, never give.
- **What people see is one saved record:** the service's last answer, and what is still wanted. The page is worked out
  from the two (`lib/online/shown.dart`). A test plays hundreds of random orders of choices, lost answers, restarts and
  a second phone.
- **Everything that waits belongs to one account.** Another account on the same phone neither sees nor sends it.
- **No difference tells a secret.** Blocked, over, full, never there: one and the same answer.
- **Do not say what cannot be known.** A client who did not send anything may have trained without internet, so it says
  "No workout on Tuesday yet", not "missed".
- **No polling.** The app asks when a page opens and when something is done. A workout together uses a web socket; the code calls it a team.

## Tests

| Command | What |
|---|---|
| `./check` | Formatting, lints, the core, the bridge and every screen |
| `service/check` | The Worker, its database and costs, and the app's own client against a real local service |

Tests use no internet and no real accounts. Google, Drive and the service have stand-ins. What only a phone can show, alerts,
the 3D player, links, signing in, Drive and messages, is tried by hand: [releasing.md](releasing.md).
