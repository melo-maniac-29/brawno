# Our own movements

Simple stretches, marching, flat walking and a low superman that the source does not have. They are made with the
motion tool of [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) (MIT)
and are under the same licence. `z_brawno.py` describes them.

Their 3D files are in `assets/3d/` and ship inside the app, so they work without a connection.
There are no common mistakes for them.

```sh
# ../upstream: the clone at the pinned commit, see ../thumbs/README.md. It is not changed.
python3 -m venv ../motion-env && ../motion-env/bin/pip install numpy numba
../motion-env/bin/python tool/motions/build.py ../upstream ../motion-work
python3 -I tool/make_manifest.py ../upstream
```

The work folder has to be new. Pictures are made from it: `node tool/thumbs/render.mjs ../motion-work <ids>`,
then `loops.mjs` in the same way. Look over every movement after a change, from several sides, with both figures.

The source highlights muscles for both sides at once, so a stretch of one side cannot light up that side only.

After a change to these files, also run the player's own classes on them, which `./check` does not do:
build the app once, then `cd android && ./gradlew :app:testDebugUnitTest`.
