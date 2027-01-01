# Exercise pictures

Renders `assets/thumbs/<id>.webp` (695, longest side 320 px) with the upstream web player and a
studio light.

Needs `webpmux` (`brew install webp`), Node 22 or newer and Google Chrome (set `CHROME` to its path if it is not in
`/Applications`). Run from the repository root:

```sh
# The upstream exercises (MIT), at the pinned commit, in a folder outside this repository.
# To take a newer commit, follow .agents/skills/update-movements/SKILL.md.
git clone https://github.com/cihataykas/talktofit-3d-exercises ../upstream
git -C ../upstream checkout 45de7f1d4e24923b362b12ef782e120f979503ff

npm ci --prefix tool/thumbs
node tool/thumbs/render.mjs ../upstream                            # everything, about 2 minutes
node tool/thumbs/render.mjs ../upstream barbell-squat              # only these

# assets/catalog.json and assets/manifest.json
python3 -I tool/make_manifest.py ../upstream

# Only when 3D files changed: our copy that the app downloads from
python3 -I tool/copy_moves.py ../upstream ../moves
```

`PAGES` (default 4) sets how many pictures render at once; lower it if memory is short.

The exercises that `tool/motions` adds are not in the clone. To make their pictures, give the work
folder of `tool/motions/build.py` in place of `../upstream`, and name them.

## How a picture is chosen

- Frame: the middle of the clip, unless that is close to the start position (alternating sides);
  then the frame farthest from the start.
- Angle: the clip's own camera. When the main muscle is on the back, views from behind are
  tried and the one showing clearly more of it wins. Lying figures are not turned.
- `views.json` overrides both, for pictures that looked wrong: `frame` is 0 to 1, `angle` is
  degrees turned from the clip's own camera.

Look over the pictures after any change.

## Moving pictures

`assets/loops/<id>.webp` is the whole clip as an endless, transparent animated WebP, with the
thumbnail's angle and one crop box for all frames. It also needs `img2webp` (`brew install webp`).
The app plays it three times and then stands still.

Only some exercises have one: those of the ready plans, their stand-ins, and those in
`offers.json`. `test/library/pictures_test.dart` fails if one is missing or one too many is there.

```sh
node tool/thumbs/loops.mjs ../upstream                   # what is missing
node tool/thumbs/loops.mjs ../upstream barbell-squat     # only these
node tool/thumbs/check_loops.mjs                         # all sound, animated and endless
```

A file that exists is skipped, so a stopped run can simply be started again. After changing
`views.json`, the page or the settings, delete the files to be made again. The script never
deletes, so after plans are replaced remove the files no longer wanted.

Those in `assets/common.json` and those that open the workout of a routine of a ready plan are
480 px on their longest side at 12 frames a second, the others 240 px at 10.

`offers.json` lists what "Machine taken?" can offer in place of a plan exercise that needs a
machine, cable, rack or bench, beside the plan's own stand-ins, to someone who has done nothing
else: every exercise the rule in `rust/core/src/swaps.rs` accepts from `assets/common.json`.
`cargo test` in `rust/core` fails when the list and the rule disagree, after a change to the rule,
the plans or the common exercises; `UPDATE_SWAPS=1` writes it anew.

To keep the size down the loops are at quality 10
(`QUALITY`), which is hard to tell from 20 at this size, with transparency in 5 levels.

`assets/kinds.json` is not generated. It was written by reading all the exercises and lists
only those that are not logged as weight and reps.
