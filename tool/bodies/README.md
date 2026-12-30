# Painted bodies

Renders `assets/body`: the standing figure from the front and the back, grey, and one see-through layer for each
muscle with that muscle red. The app lays the layers over the grey figure, darker for more sets.

Needs what `tool/thumbs` needs, the upstream clone at the same commit, and Python with NumPy. Run from the
repository root:

```sh
npm ci --prefix tool/thumbs
PYTHON=python3 node tool/bodies/render.mjs ../upstream
```

The bodies are those in `assets/3d/rigs`; the muscle areas are `motions/muscles.py` of the clone. The chest is
smoothed, because these pictures are shared. Look over the pictures after any change.
