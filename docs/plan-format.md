# Plan format

A plan is a set of routines to do in turn. The plans that come with the app, and the ones people share, are the same kind of JSON file. Adding a file to `assets/plans/` adds a plan; no code changes.

```json
{
  "format": 1,
  "title": "2 days a week without equipment",
  "about": "For anyone starting out.",
  "author": "Brawno",
  "place": "none",
  "days": 2,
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
| `about`, `author` | Optional. |
| `place` | `gym`, `dumbbells` or `none`. |
| `days` | Days a week, 1 to 7. |
| `id`, `swaps` | Exercise ids from `assets/catalog.json`. People's own exercises cannot be used, because other phones do not have them. |
| `count` | How many sets like this one. 1 if left out. |
| `type` | `normal`, `warm-up`, `drop` or `failure`. Normal if left out. |
| `reps` | Lowest and highest, for exercises counted in reps. |
| `seconds`, `metres` | For exercises done for time. `metres` is optional. |
| `rest` | Seconds after each set. 0 for none. |

A plan never holds weights, history or anything else about the person who made it.

Limits: 256 KB, 14 routines, 30 exercises in each, 20 sets for each exercise. `rust/core/src/plans.rs` checks all of this.

**How it grows:** a new field that an older app can safely skip is simply added, and older apps ignore it. A change that would make an older app show the plan wrongly raises `format`. When a plan is published, unknown fields are refused, so typos are noticed.

 `cargo test --manifest-path rust/core/Cargo.toml --test plans` checks every file in `assets/plans/`.
