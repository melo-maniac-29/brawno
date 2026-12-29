# fit-app: open-source workout tracker — design

Date: 2026-12-28. Status: builder check done; updated 2026-12-29 after a hands-on
flow study (`docs/research/2026-12-29-workout-app-flow-study.md`). Owner approved the design, all
screens (`docs/design/screens.html`) and the build order on 2026-12-29.
"fit-app" is a working title. The public name is undecided and must not resemble "Hevy".

Items marked **(owner)** were decided or asked for by the owner. Items marked **(proposal)** are the
author's calls, open to correction.

## Intent

- **(owner)** An open-source workout tracker app like Hevy, good for the open-source community.
- **(owner)** Learn from how Hevy structures its screens and flow. Do not copy its UI or content;
  design a better UI of our own.
- **(owner)** Use the 3D exercises from https://github.com/cihataykas/talktofit-3d-exercises.
- **(owner)** Flutter screens with a Rust core (approach A below).
- **(proposal)** What sets it apart: 3D form guidance inside the live workout, no paid limits,
  fast one-thumb logging, and working fully offline with no account.

## Goals for version one

1. Log a full gym session one-handed, offline, without losing data.
2. Plan sessions as reusable routines and see past workouts.
3. See progress: records and graphs, for all time.
4. Show correct form and common mistakes in 3D from within a workout.

**(owner)** Later steps add Google sign-in, backup to the user's own Google Drive, a marketplace of
shared routines, and training together with friends. See "Online features".

## Non-goals for version one (proposal)

Social feed, accounts, online features, coaching, AI plans, nutrition, watch apps, ready-made programme
library, body measurements other than body weight, progress photos, supersets, web or desktop versions, translations.

## Anti-goals

- Anything taken from Hevy: code, images, animations, text, icons, name or branding. No decompiling.
  Flow is studied only from public pages and ordinary use of the app.
- Losing or silently changing a logged set.
- Needing a network connection to log a workout.
- Limits on routines, exercises or history.

## Approaches considered

| | Trade-off |
|---|---|
| **A. Flutter + Rust core (picked by owner)** | Smooth UI on both platforms and a reusable Rust core; costs two languages and a bridge |
| B. All Rust with Dioxus | One main language and easy reuse of the 3D web player; web-view screens and younger mobile tooling |
| C. Flutter only | Simplest; no Rust, which the owner wants |

## Architecture

```
Flutter (Dart)      screens, navigation, animation, rest alerts, downloads
      |  flutter_rust_bridge
Rust core           data model, SQLite storage, workout rules, records, graphs data
      
Flutter platform view
      |
Android: exercise-player.aar      iPhone (later): Swift ExercisePlayer package
```

- **Rust owns all persistent data and rules.** Dart holds only view state. Dart never touches the
  database.
- The core is a plain Rust crate with no Flutter knowledge, plus a thin bridge crate, so others can
  reuse the core.
- The bridge is `flutter_rust_bridge`: pin a stable release, not a beta.
- Storage is one SQLite file in the app's private folder, with versioned migrations.
- Dart passes the current time and the storage path into the core, so rules can be tested exactly.

## Data model

- **Exercise**: stable text id, name, kind, muscles with share, source (`catalog` or `custom`),
  optional 3D clip id. Kinds: weight and reps, bodyweight reps,
  bodyweight plus added weight, bodyweight minus assistance, duration, distance and duration.
- **Routine**: name, optional folder, order, exercises. Each routine exercise has notes and planned
  sets (type, target weight, target reps or range, target duration or distance, rest seconds).
- **Alternatives**: an ordered list of swap exercises on a routine exercise, for busy machines.
- **Body weight**: dated entries, stored in grams.
- **Workout**: name, start, end, notes, optional source routine, status `active` or `finished`.
- **Workout exercise / Set**: order, type (normal, warm-up, drop, failure), weight, reps, duration,
  distance, rest seconds, completed time, optional effort rating (RPE). Planned targets and actual
  values are stored separately.
- **Workout exercise** also has an optional superset group. Version one stores RPE and superset groups
  from imports and shows them read-only in history; it has no controls for entering them.
- Weight is stored in whole grams and distance in whole metres; kg/lb and km/mi are display choices.
- Editing a routine never changes past workouts. A workout copies what it needs when it starts.
- Deleting a custom exercise that has history hides it rather than erasing that history.

## Screens and flow

Four tabs: Workout, Library, Together, You. The app opens on Workout. All visual design is ours; the
approved screens are the reference for layout, wording and both themes. Until its build step ships, a
feature is left out of the app, not shown disabled: version one has Workout, Library and You.

**Visual rules:** 3D bodies carry the design; almost no boxes. One coral accent (`#ff6f61`). One large
main button per screen, low down. Hanken Grotesk, bundled, tabular numbers. Touch targets at least
48 px. Body text contrast at least 4.5:1 in both themes. Theme setting: System, Dark, Light.

**Workout (opening screen)**
- Resume card if a workout is active; otherwise the next routine: the one after the last routine done,
  in list order. With no history, the first routine. With no routines, "Empty workout" and "New routine".
- Below it, the other routines. Create, edit, duplicate, reorder, delete; start from any routine.
  Folders are stored for imports but have no screen in version one.

**Library**
- All exercises with search and muscle filter; create custom exercises, optionally borrowing a 3D movement.
- Exercise page: 3D view, muscles, common mistakes, and the user's history, graph and records.
- Shared routines appear here once the marketplace ships.

**You**
- Month calendar, a plain sentence before any graph, progress for the main lifts.
- All workouts, opening a past workout, which can be edited or deleted.
- Sets per muscle for the week, using each exercise's main muscles. Body weight log with a graph.
- Settings, including theme, units, rest, backup and export.

**Live workout**
- Top: routine name, elapsed time, Finish.
- A dock at the bottom always shows the current set: large weight and reps, steppers, and Done. While
  resting it turns coral, the colour drains with the time left, and it offers Undo set, −15, +15 and
  Start next set.
- The current exercise: rows of set | last time | today | done; others are one line each. Columns change with exercise kind.
- "Last time" means the same set position in the most recent
  finished workout containing that exercise, whatever the routine.
- Rows start filled in, each field on its own: the routine's target if it has one, otherwise the
  previous value, otherwise blank. A rep range starts at its lower number. Filled-in values look different until the
  set is done. Tapping done accepts them, so an unchanged set takes one tap.
- Weight and reps can be stepped up or down directly on the current set, without opening a pad. Typing
  uses our own number pad. Both sit within reach of one thumb.
- Completing a set starts its rest timer. Rest is per set, 90 seconds by default, and can be changed or
  turned off; adding a set copies the one above.
- A new record is shown as soon as the set is ticked.
- **Swap** shows the routine's alternatives first, then the full list. Swapping loads the new exercise's
  own previous values. It affects today only and does not trigger the routine question at the end.
  Sets already ticked stay with the original exercise.
- The workout can be shrunk to a bar above the tabs, with elapsed time, current exercise and rest left.
  Discard is not on that bar, to avoid accidents.
- The screen can stay awake during a workout (setting, on by default).
- A form button opens the 3D exercise as a sheet without leaving the workout.
- Add, reorder, replace and remove exercises. Every change is saved at once.
- Only one workout can be active. It survives the app being closed or the phone restarting.

**Finish**
- Edit name, duration and notes; see sets, volume and new records.
- If sets are unticked, say how many and offer to go back. They are dropped only after confirmation. Discarding also needs confirmation.
- If started from a routine, ask whether to update it only when exercises or sets were added, removed,
  permanently replaced or reordered. Lifting different weight or reps never asks and never changes the targets.

## First time in the app (proposal, 2026-12-29)

Three steps, no account, no paywall, and no personal questions. Every step can be skipped.

1. **Welcome:** one moving 3D exercise, "Know what to lift next, and how", and Start training.
2. **Two taps:** where you train (gym, dumbbells at home, no equipment) and how many days a week
   (1 to 6). Or "I have my own routine", which opens the editor, or "Just start", an empty workout.
3. **Your plan:** the ready routines with their exercises moving. Every one can be changed or left out.
   "Use this plan" saves them as normal routines and lands on the Workout tab with the first one next.

- kg or lb and km or miles come from the country of the SIM, or the phone's region without one, and are shown on step 2, one tap to change.
- The first workout has no last time, so weights start blank with one line of help: pick a weight you
  could lift two more times. Swap and Form are pointed out once, where they are, not in a tour.
- Notification permission is asked at the first rest, with the reason, never at start.
- Ready plans are plan files (`docs/plan-format.md`), the same format the marketplace uses. They work offline, and can be opened again from New routine.
- A restore link joins the welcome screen when backup exists. Friends and shared routines are offered
  later, where they are useful. Deleting every routine does not bring the welcome back.

## Rules

- **Volume**: weight × reps over completed sets, excluding warm-ups.
- **Records** (excluding warm-ups): heaviest weight, best estimated one-rep max, best set volume; most
  reps for bodyweight; longest duration; longest distance. Estimated one-rep max uses Epley,
  `weight × (1 + reps / 30)`, the weight itself at 1 rep, and is not computed above 12 reps.
- **Added weight**: records use the added weight and most reps. **Assistance**: the record is the least
  assistance, and most reps. Neither has a one-rep max or counts towards volume, because body weight
  is not tracked.
- Records are always calculated from history, so editing or deleting a workout corrects them.
- The rest timer is based on its end time, not a running counter, and alerts through a scheduled local
  notification so it works with the screen locked. If notification permission is refused, the timer
  still works in the app.

## 3D exercises

- Source pinned to release `v2.0.2` (commit to be recorded by the builder). MIT licensed. The app has a
  licences page including the player's licence and the separate `gym3d` licence.
- The TalktoFit name and logo are not licensed to us and are not used as branding.
- `catalog.json` ships in the app, so all 680 exercises can be searched and logged offline from first
  launch. The catalogue does not give exercise kind; we keep our own reviewed mapping file, defaulting
  to weight and reps.
- Clips average about 0.15 MB. Clips, rigs, equipment and skins total about 286 MB and are not bundled.
- A build script reads each clip's header and writes a manifest: every file a clip needs, with size and
  SHA-256. The app downloads the missing files, checks them, moves them into place and keeps them.
- Files are fetched over HTTPS from a base address set in one place: initially the pinned upstream
  commit on GitHub. Moving to our own hosting must need only that setting.
- The Android player has a constructor that reads from a normal folder, so downloaded files work with
  the stock library.
- If a clip is missing and the phone is offline, show muscles and mistakes as text with a retry button.
  Logging is never blocked.
- User can pick the male or female body and clear downloaded files in Settings.

## Backup and export

- Backup: all of the user's data as versioned JSON through the system share sheet. Workouts can also be
  exported as CSV, for spreadsheets only.
- Restore: loads our own JSON backup, all or nothing. It replaces everything on the phone, after a clear
  warning and an automatic safety copy of the current data.

## Online features (after version one) (approved by owner 2026-12-29)

Replaces the earlier design: Firebase, plus a marketplace made of GitHub pull requests. That design
broke with success: one person approved every plan by hand, every phone downloaded the whole list, a
deleted plan stayed in git history, and the app was tied to one company's database.

**Principle:** the phone is the main copy. Logging never needs an account, a network or our service.
If the service is down or closed for good, only browsing, sharing and Together stop.

```
Phone (Rust core, SQLite)
  |-- Google Drive app folder      private backup, straight from the phone, never through us
  `-- our API, versioned (/v1)     one small Rust service on Cloudflare Workers
        |-- D1 (SQLite)            accounts, plans, friends, reports
        `-- Durable Object         one per live session, passes sets between friends
```

**Why one small service of our own**
- The app knows only our API, on a web address we own. What is behind it can change without an app update.
- The plan check is the same Rust code on the phone and in the service, so they cannot disagree. This
  needs the check split from SQLite into its own crate, done when the service is built.
- The service is in the public repo and standard SQL, so it can be moved or run by others.

**Accounts**
- Google sign-in, asked for only when publishing or using Together. Browsing needs no account.
- Our own random account id, with the sign-in linked to it, so Apple sign-in can be added for iPhone.
- We store a chosen name and the sign-in id. No email address, no workouts.
- Drive (`drive.appdata`) and Calendar (`calendar.app.created`) are separate, optional permissions.

**Marketplace**
- **Plans are plan files** (`docs/plan-format.md`). An edit replaces the published file and raises its
  version number; the service keeps no earlier versions. Someone who added a plan keeps their own copy,
  may be told there is an update, and nothing changes until they accept.
- **Finding:** search and filters (place, days, muscles) run in the service and return pages of 20. The phone never
  downloads the whole list. Order by how many people really train with it, not stars.
  Counts are anonymous, sent only by people who agree.
- **Sharing by link** works at once and is not listed anywhere.
- **Listing publicly:** automatic checks, then a person reviews a new author's first plan. After that
  the author publishes directly. Enough separate reports hide a plan until someone looks. Moderators are a role,
  so trusted people can help the owner.
- **Remix:** a changed copy credits the original.
- **Own exercises:** a plan can carry the name, kind, muscles and borrowed 3D movement of exercises its
  author made. Add this to format 1 before the first public release, or it costs a new format.
- No uploaded pictures or video. Pictures come from the exercises.

**Together**
- Friends by invite link that both accept. Nothing is visible until then; privacy starts at "Only me".
- A live session is one Durable Object with web sockets. It holds the sets while people train and is
  removed afterwards. Each phone saves only its own workout, so a lost connection loses nothing.

**Safety, required by the stores:** report, block, removal, contact address, and deleting the account
and everything it published, for real, from inside the app. Limits per account and per address.

**Cost** (checked 2026-12-29; check again before building)

| | Free plan | $5 a month plan |
|---|---|---|
| Requests | 100,000 a day | 10 million a month, then $0.30 a million |
| Database reads | 5 million rows a day | 25 billion a month |
| Database writes | 100,000 rows a day | 50 million a month |
| Database size | 5 GB in total | 5 GB, then $0.75 a GB a month |

- On the free plan, going over gives errors until the next day, not a bill. The app shows online
  features as resting and logging carries on.
- At a guess of 10 requests for each person who goes online in a day, free covers about 10,000 a day.
- Each free request may use 10 ms of processor time. Prove the Rust plan check fits, with a plan at
  the size limit, before building the rest.

**Order:** each step is useful alone.
1. With the backup step: share a plan as a file through any chat app. No service, no account.
2. Service with browsing and share links. 3. Sign-in, publishing and review. 4. Together.

## Release

- Version one is Android. iPhone follows and does not hold it up.
- **(owner)** Avoid store fees for now. Start with a signed APK on GitHub Releases, no cost.
- Google is extending developer verification worldwide in 2027. Unregistered apps then need adb or
  Android's one-time "advanced flow" with a one-day wait. A free limited distribution account covers up
  to 50 devices. Beyond that, a full account costs $25 once. Re-check the rules before releasing.
- Apple's $99 a year is only needed for an iPhone release and can wait indefinitely.
- F-Droid bans closed Google libraries, so keep all Google code behind one build flavour that can be left out, and
  build the player from its pinned source.
- Keep the signing key backed up outside the repo; losing it means users cannot update.
- The public name and permanent app ID must be settled with the owner before the first public release.

## Constraints

- Android 12 (API 31) or newer, set by the 3D player. iPhone later needs iOS 18 or newer.
- Android first. iPhone starts once full Xcode is installed on the owner's Mac.
- The player builds against Android SDK 36; this Mac has 35.
- The repo uses the owner's personal GitHub identity, already configured locally. Do not change global
  git settings, and do not create or push to a remote without asking.
- No analytics or tracking. In version one the only network use is exercise downloads.
- Our code is MIT licensed (proposal), matching the 3D exercises. Do not copy code from the GPL or AGPL
  trackers.

## Build order

1. **Risk test (throwaway quality, Android):** a Flutter app shows one 3D exercise from a downloaded
   folder, and Rust saves one set that is still there after a restart. Pass: the 3D view plays
   smoothly inside a Flutter sheet on a real phone, or on an emulator if no phone is available, with
   the real-phone check noted as outstanding. If it fails, stop and return to the owner.
   Passed: `docs/research/2026-12-29-risk-test-results.md`.
2. **Core app:** exercises, routines, live workout, finish, history. Usable in the gym after this.
3. **Progress and data:** records, graphs, backup file, restore, sharing a plan as a file. First public APK.
4. **Google sign-in and Drive backup**, then optional Calendar.
5. **Marketplace.**
6. **Together:** friends, profiles, live sessions.
7. **iPhone**, only if the yearly fee is worth it.

Each step gets its own plan.

## Quality

- Rust core: tests for rules, storage, migrations and restore, including damaged backup files.
- Flutter: tests for the live workout, including closing the app mid-session.
- One full run on Android: create routine, start, log, close app, resume, finish, see history.
- Text scales with system settings, controls have screen-reader labels, and light and dark themes work.

## Left to the builder

State management, SQLite library, chart library, folder layout, exact step sizes, number pad details,
and motion details.
