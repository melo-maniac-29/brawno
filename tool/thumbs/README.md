# Exercise pictures

Renders `assets/thumbs/<id>.webp` (689, longest side 320 px) with the upstream web player and a
studio light.

Needs Node 22 or newer and Google Chrome (set `CHROME` to its path if it is not in
`/Applications`). Run from the repository root:

```sh
# The upstream exercises (MIT), at the pinned commit, in a folder outside this repository.
git clone https://github.com/cihataykas/talktofit-3d-exercises ../upstream
git -C ../upstream checkout bb23e63eb1ffb52d192842584e12abadb783ffe4

npm ci --prefix tool/thumbs
node tool/thumbs/render.mjs ../upstream                            # everything, about 2 minutes
node tool/thumbs/render.mjs ../upstream barbell-squat              # only these

# assets/catalog.json and assets/manifest.json
python3 -I tool/make_manifest.py ../upstream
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

`assets/loops/<id>.webp` is the whole clip as an endless, transparent animated WebP, 240 px on
its longest side, with the thumbnail's angle and one crop box for all frames. It also needs
`img2webp` (`brew install webp`).

```sh
node tool/thumbs/loops.mjs ../upstream                   # about 10 minutes, about 40 MB
node tool/thumbs/loops.mjs ../upstream barbell-squat     # only these
LARGE=1 node tool/thumbs/loops.mjs ../upstream           # assets/loops_large, about 9 MB
node tool/thumbs/check_loops.mjs                         # all there, animated and endless
```

A file that exists is skipped, so a stopped run can simply be started again. After changing
`views.json`, the page or the settings, delete the files to be made again.

`assets/loops_large/` holds sharper ones, 480 px at 12 frames a second, for the exercises in
`assets/common.json` and those that open the workout of a routine of a ready plan.
The script never deletes, so after plans are replaced remove the files no longer wanted. The app shows them where the
figure is big, and the small loop for every other exercise.

The loops run at 10 frames a second (`RATE`). To keep the size down they are at quality 10
(`QUALITY`), which is hard to tell from 20 at this size, with transparency in 5 levels.

`assets/kinds.json` is not generated. It was written by reading all the exercises and lists
only those that are not logged as weight and reps.
