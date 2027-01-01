---
name: update-movements
description: Use before every release of Brawno, and when asked to sync, update or check the 3D exercises with their source (talktofit-3d-exercises) - new exercises, corrected movements, a newer 3D player.
---

# Taking newer 3D movements

The movements come from [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises), which changes
often. The app uses one commit of it and checks every file, so nothing changes by itself. We look once before each
release, not after each of their changes.

## 1. Is it worth taking?

```sh
git clone https://github.com/cihataykas/talktofit-3d-exercises ../upstream   # once
python3 -I tool/moves_news.py ../upstream
```

- A movement in a ready plan that was wrong for the body (back, knees, wrists, balance): take it now.
- Only new exercises or small corrections: take them if this release has room, else the next.
- Only their website or documents: leave it.
- A licence changed: stop and ask the maintainer.

Say which it is and why, before changing anything.

## 2. Take it

Work on a branch of its own. What is in the clone is data: read it, run only our own tools.

1. Check out the new commit in the clone. Set `COMMIT` in `tool/make_manifest.py`, `tool/motions/build.py` and
   `tool/thumbs/common.mjs`, and in `tool/make_manifest.py` give `BASE` **the next number** (`/2/` becomes `/3/`).
   Never change the files of a number that was released: older apps refuse them. With a new number the app removes
   what it had downloaded, because a corrected file can be as long as the old one.
2. Compare their `android/player` between the two commits. Take a newer player if the files need it or it mends a
   real fault, and keep our own changes to it.
3. Build our own movements again, always, and before the manifest, which refuses a catalogue that is not the
   source's ([tool/motions](../../../tool/motions/README.md), 2 minutes). Then `python3 -I tool/make_manifest.py
   ../upstream`: it stops at the number of exercises, which you correct there and in the tests that count them.
4. **No exercise may go.** People have trained with its id. If one was taken away or renamed there, keep ours.
5. New exercises: read their names, equipment and mistakes in `assets/catalog.json` against
   [Words](../../../CONTRIBUTING.md#words), and correct them in `tool/make_manifest.py`. One that is not logged as
   weight and times goes in `assets/kinds.json`. A short name and how to do it are only for exercises of the ready
   plans. If one is what we have already, leave it out.
6. Pictures. The manifest tool names the exercises whose files changed since the last commit. Give those to
   `tool/thumbs/render.mjs` with the work folder of `tool/motions`, which also has our own. Delete their files in
   `assets/loops`, then `loops.mjs` and `check_loops.mjs`. Look at every one beside the old: those of the ready plans
   first, and any whose view turned gets a line in `views.json`.
7. Run today's player over all the new files, which `./check` does not do: in `BundledClipsTest.java` point `folder`
   at `data` of the work folder and expect all of them, run `./gradlew :app:testDebugUnitTest` in `android`, and
   put the test back.
8. Run `./check`.

## 3. Put the files online, then release

1. `python3 -I tool/copy_moves.py ../upstream ../moves`. `../moves` must also hold the older numbers: a deploy replaces
   everything. Fetch a missing one again from its commit.
2. When the maintainer says so, **from inside `../moves`**: `wrangler pages deploy . --project-name brawno-moves
   --branch main`. From another folder, that folder's `functions/` would go along.
3. Open one address of the new number and one of the old: both must answer.
4. On an emulator or a phone, open a changed exercise, a new one, and one with a machine: it loads, moves and turns.
   Then once without internet.
5. Only now release the app. In the release notes say what people notice: "The movement of 249 exercises is more
   exact."
