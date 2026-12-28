# Flow study: Hevy 3.6.2 on Android

Date: 2026-12-29. Studied through ordinary use of the app on a phone with a free account. No
decompiling, and no images, text or assets were taken. These are notes on flow, not a design to copy.

## Map

- **Home**: public or followed workouts.
- **Workout**: start empty; routines in folders, each with a start button; new routine; explore
  ready-made programmes.
- **Profile**: activity graph, then Statistics, Exercises, Measures, Calendar, then past workouts.
- **Live workout** opens over the tabs. It can be shrunk to a bar above them, showing elapsed time and
  current exercise, with buttons to reopen and discard.

## Live workout

| Observed | What we do |
|---|---|
| Rows show set, previous, weight, reps and a tick. An exercise added to an empty workout brings back last time's sets and values | Same idea |
| Starting from a routine with no target for a field shows 0, even when last time's value is beside it | Fill each field on its own: target, then last time, then blank |
| Own number pad with plus, minus and next | Match it, and allow changing weight without opening a pad |
| Rest time is one value per exercise and was off by default | Rest per set, on by default |
| Tapping the set number changes type (warm-up, normal, failure, drop) or removes the set | Similar |
| Exercise menu: reorder, replace, superset, remove | Similar, without supersets at first |
| Replace is a general action; people can only list preferred swaps in notes | Alternatives as a real feature |
| Exercise page has summary, history and how-to, with an animation from one angle | 3D view that turns, with common mistakes |
| Ticking a set updates volume, set count and a small muscle map | Volume and set count |

## Finishing

- Finish went to the save screen with sets still unticked, and showed no warning. We warn.
- The save screen has title, notes, duration, volume, sets, media, date, gym, visibility and routine
  settings. Visibility was "Everyone". Ours is private, with fewer fields.
- With an added set, saving asks whether to update the routine or keep the original.
- A separate switch, on by default and one screen deeper, replaces the routine's values with today's.
  We never change targets unasked.
- After saving: a celebration and share screen.

## Limits met on the free account

- A fifth routine is blocked by an upgrade prompt.
- Set count per muscle group is paid.
