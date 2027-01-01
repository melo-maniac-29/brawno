# Plan format

A plan is a set of routines and the days of the week they are done on. A plan of one routine on at most one day is a one-day workout; all others are a whole week, also one that repeats a single routine. The plans that come with the app, and the ones people share, are the same kind of JSON file. Adding a file to `assets/plans/` adds a plan; no code changes. Lists show the gym first, then by days, then in the order of the file names, so those are `<place>-<days>-<order>-<what>.json`, with `<order>` in two digits so that 10 does not come before 2. So a folder lists by place, then days, then order.

The app shares a plan as a `.json` file through Android's share sheet, and opens one chosen with the system's file picker or sent by another app as `application/json`. Either way it shows what is in it first.

```json
{
  "format": 1,
  "title": "2 days a week without equipment",
  "about": "For anyone starting out.",
  "author": "Brawno",
  "place": "none",
  "days": 2,
  "week": [0, null, null, 0, null, null, null],
  "routines": [
    {
      "name": "Full body A",
      "exercises": [
        {
          "id": "push-up",
          "notes": "Hands under the shoulders",
          "swaps": ["bodyweight-knee-push-ups"],
          "sets": [
            { "type": "warm-up", "reps": [5, 5], "rest": 60 },
            { "count": 3, "reps": [5, 15], "rest": 90 }
          ]
        },
        { "id": "hand-plank", "sets": [{ "count": 2, "seconds": 30, "rest": 60 }] }
      ]
    }
  ]
}
```

| Field | Meaning |
|---|---|
| `format` | Always 1 today. An app that is too old for a file asks for an update. |
| `about`, `author` | Optional. Publishing drops `author`: the publisher's profile says who made it. |
| `place` | `gym`, `dumbbells` or `none`. |
| `days` | Days a week, 1 to 7. |
| `week` | Optional. Seven entries, Monday first: each the index of a routine (0 is the first) or `null` for rest. Every routine has a day, not all are rest, and there are as many training days as `days` says. Without it, `days` spreads the routines in turn: 1 Mon; 2 Mon Thu; 3 Mon Wed Fri; 4 Mon Tue Thu Fri; 5 Mon to Fri; 6 Mon to Sat; 7 all. With more routines than days, those left over are shown as "Also in this plan" and saved with the rest. |
| `part` | Optional. `warm-up` or `stretch`; left out for the workout itself. A routine is warm-up, then workout, then stretch, whatever the order in the file. This is not the set `type` `warm-up`, a practice set before the real ones of a lift. |
| `id`, `swaps` | Exercise ids from `assets/catalog.json`, or of an exercise described under `exercises`. |
| `exercises` | Optional. Exercises the author made, at most 50: see below. |
| `count` | How many sets like this one. 1 if left out. |
| `type` | `normal`, `warm-up`, `drop` or `failure`. Normal if left out. |
| `reps` | Lowest and highest, for exercises counted in reps. |
| `seconds`, `metres` | For exercises done for time. `metres` is optional. |
| `rest` | Seconds after each set. 0 for none. |

Other phones do not have an exercise its author made, so the plan describes it, next to `routines`:

```json
"exercises": [
  { "id": "own:0123456789abcdef0123456789abcdef", "name": "Towel press", "kind": "weight-reps", "muscle": "Chest", "movement": "push-up" }
]
```

The `id` is given by the app and is the same in every file, so opening a plan twice does not make the exercise twice. `kind` is `weight-reps`, `bodyweight-reps`, `bodyweight-added`, `bodyweight-assisted`, `duration` or `distance-duration`. `movement` is optional: the exercise from the catalogue whose 3D movement is shown.

A plan never holds weights, history or anything else about the person who made it.

Limits: 256 KB, 14 routines, 30 exercises in each, 20 sets for each exercise. `rust/plan` checks all of this, for the app and for the online service.

**How it grows:** a new field that an older app can safely skip is simply added, and older apps ignore it. A change that would make an older app show the plan wrongly raises `format`. When a plan is published, unknown fields are refused, so typos are noticed.

## The plans that come with the app

Each is a complete session, or a week of them: warm up, workout, stretch (the `part` of each exercise). `cargo test --manifest-path rust/core/Cargo.toml --test plans` computes these rules from the files:

- Every routine has the three parts, in this order. The warm-up starts with a few easy minutes (in the gym 5 on a bike or machine, with swaps; at home at least 2), then 2 or 3 loosening moves, at least one for each half of the body the workout trains hard. The first weighted lift has practice sets, with no more reps than the work, and a barbell squat or deadlift is the first or second exercise. It ends with 2 to 4 stretches or slow moves for muscles that were used; a held stretch is 30 seconds.
- Each week gets enough working sets for every muscle (a whole set for a main muscle, half for a helper), and no more than 24. Where a muscle gets less, `about` names it. What counts is what the app counts: not cardio (carries and sleds do), balance or mobility moves.
- Lifting has 4 to 30 reps and 30 to 180 s rest, and no set to failure. A swap is counted the same way (reps or time) and trains the same main muscle group.
- A week whose file name ends in `-start` is for someone new or unsteady. It uses only the exercises on the test's list for it, balance moves say to hold on (hip circles too in the steady one), no two strength days are next to each other and no exercise has more than 3 working sets. The first start offers such a week at the gym to someone new, and the steady one to whoever wants to go gently or taps the row under another plan. No plan names a doctor: every plan's page does. A barbell squat or bench press says to set the safety bars.
- A week at the gym that is not for someone new has a sentence in `about` beginning "For people who" and saying they lift. The app shows that sentence to someone who does not, and lists the plan after the gentler ones.
- No muscle gets four hard sets or more on two days in a row (core aside), and heavy squat or hinge work is never on two days in a row.
- No two sessions of a week are nearly the same. Neither are two plans' sessions, unless one plan is the other with days added.
- Exercises and swaps fit the place. Every machine but the pulldown has a swap that a small gym has.
- The gym has a week for 2 to 6 days, dumbbells for 2 to 5, no equipment for 2 to 4; where a number is missing, the app offers the nearest. Every place has a single session for those who train once.
- Titles are unique, no day is named with a letter (A, B), and `about` says who the plan is for.
- A title says who and how often, a day says which body parts. Neither uses gym talk such as push, pull, hinge or split.

A title that says how long it takes ("20 min") is checked against the app's own estimate by `test/plans/plans_test.dart`, which also keeps every session under 75 minutes in the gym and 55 at home. The estimate is, for each exercise, its set-up (30 s without equipment, 60 s with dumbbells, bands or kettlebells, 120 s with machines or cables, 150 s with a barbell) and each set at 3 s a rep (the middle of its range) or its time, plus its rest; exercises done for one arm, leg or side and then the other count the work twice. Rounded to 5 minutes. Only the exercises of the ready plans and their stand-ins have a moving picture; after changing the plans, make the missing ones with `node tool/thumbs/loops.mjs ../upstream` (see `tool/thumbs/README.md`). The estimate counts all three parts.
