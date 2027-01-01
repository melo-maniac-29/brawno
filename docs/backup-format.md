# Backup format

A backup is one JSON file with everything a person has in the app: the exercises they made, their routines, their weeks and changed dates, their finished workouts, their body weight and their settings. The running workout is left out. Restoring it replaces everything on the phone.

```json
{
  "format": 2,
  "made_ms": 1798531200000,
  "settings": {
    "theme": "system", "pounds": false, "miles": false, "rest_s": 90,
    "keep_awake": true, "female_body": false, "welcomed": true,
    "no_alerts": false, "training_alert": true, "weight_steps": { "lat-pulldown": 5000 }
  },
  "exercises": [
    { "uid": "0123456789abcdef0123456789abcdef", "name": "Towel row", "kind": "bodyweight-added", "muscle": "Lats", "movement": "push-up" }
  ],
  "routines": [
    {
      "uid": "11111111111111111111111111111111",
      "name": "Pull",
      "exercises": [
        {
          "exercise": "own:0123456789abcdef0123456789abcdef",
          "notes": "Slow",
          "swaps": ["lat-pulldown"],
          "sets": [{ "type": "normal", "weight_grams": 5000, "reps": 8, "reps_max": 12, "rest_s": 90 }]
        }
      ]
    }
  ],
  "workouts": [
    {
      "uid": "22222222222222222222222222222222",
      "name": "Pull",
      "started_ms": 1798444800000,
      "ended_ms": 1798448400000,
      "routine": "11111111111111111111111111111111",
      "exercises": [
        {
          "exercise": "lat-pulldown",
          "sets": [{ "type": "warm-up", "weight_grams": 30000, "reps": 10, "rest_s": 60, "done_ms": 1798444900000 }]
        }
      ]
    }
  ],
  "body_weight": [
    { "uid": "33333333333333333333333333333333", "grams": 80000, "at_ms": 1798400000000 }
  ],
  "weeks": [
    {
      "uid": "44444444444444444444444444444444",
      "name": "Mine",
      "days": ["11111111111111111111111111111111", null, null, "11111111111111111111111111111111", null, null, null],
      "active_since": "2026-12-29"
    }
  ],
  "day_changes": [
    { "date": "2026-12-31", "routine": "11111111111111111111111111111111" },
    { "date": "2027-01-04" }
  ]
}
```

`weight_steps` holds the steps of weight chosen for exercises, in grams, with the exercises named as in routines. It is left out when there are none, as in older files.

`notes_cleared` says, for an exercise whose note was cleared, when the workout it was cleared in started, in
milliseconds. Notes of earlier workouts are not offered again. It is left out when there are none.

`training_alert` is whether the person wants the alert on training days. It is left out until they were asked or used the switch, as in older files.

`bar_grams` is what the empty bar weighs, for the plates of each side. It is left out for the usual bar (20 kg, or 45 lb), as in older files; an older app skips it.

| Field | Meaning |
|---|---|
| `format` | 3 for a file where a workout has `with`, else 2 for one with `weeks` or `day_changes`, else 1. An app that is too old for a file asks for an update. |
| `made_ms` | When the backup was made. |
| `uid` | The same thing's name on every phone, 32 hexadecimal digits. Row numbers are never written. |
| `exercise`, `swaps` | A shipped exercise by its id from `assets/catalog.json`, or one from `exercises` as `own:` and its uid. |
| `part` | Optional, on an exercise of a routine or workout: `warm-up` or `stretch`, as in [plan files](plan-format.md). Left out for the workout. A workout that trained nothing of its workout part keeps one exercise of it with an empty `sets`; the app does not show it. |
| `movement` | Optional. The shipped exercise whose 3D movement an own one borrows. |
| `hidden` | True for a deleted exercise that history or a routine still uses. |
| `kind`, `type` | The same words as in [plan files](plan-format.md). |
| `routine` | The uid of the routine a workout was started from. |
| `routine_deleted` | True where that routine no longer exists. |
| `with` | Optional, on a workout: who it was trained with, as `account` (their account's id) and `name`. |
| `reps_max` | The top of a planned rep range, where there is one. |
| `weeks` | Optional. `days` are seven routine uids from Monday, null for rest. |
| `active_since` | Only on the one week in use: the local date it started being used. |
| `day_changes` | Optional. What to do on one local date instead of the week; without `routine`, rest. |
| `app_routine` | Optional, on a changed date: the uid of what the app itself put there, as when a first week begins with its first workout. A date whose `routine` is the same is not a change somebody made. |

Weights are grams, distances metres, durations and rests seconds, instants milliseconds since 1970 in UTC. A number that was never entered is left out, as are empty `notes` and `swaps` and false flags.

Exercises are in the order they were made, routines in their order in the app, workouts and body weights oldest first, weeks in the order they were made and changed dates by date.

A restore checks the whole file before it touches anything, and then writes it in one transaction. It is refused while a workout runs, for a newer `format`, for an exercise this app does not know, for a file over 64 MB, and for anything that is not a sound backup.

**How it grows:** a new field that an older app can safely skip is simply added, and older apps ignore it. A change that would make an older app lose or show wrongly what matters raises `format`.

## CSV

The CSV export is for spreadsheets only and cannot be restored. It has one row for each done set of the finished workouts, oldest first: `started_utc`, `workout`, `exercise`, `set` (counted within the exercise), `set_type`, `weight_kg`, `reps`, `duration_s`, `distance_m`, `rest_s`, `exercise_notes`, `workout_notes`, `part` (`warm-up`, `workout` or `stretch`). It is UTF-8 with a byte order mark. Text that a spreadsheet would run as a formula starts with an apostrophe.
