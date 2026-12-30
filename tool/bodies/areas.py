"""Writes each body at rest, with the triangles of every muscle, for render.mjs.

Usage: python3 areas.py <upstream clone> <folder to write to>
"""
import json
import sys
from pathlib import Path

import numpy as np

clone, out = Path(sys.argv[1]), Path(sys.argv[2])
sys.path.insert(0, str(clone / 'motions'))
import muscles  # noqa: E402
from rig import Rig  # noqa: E402

for sex in ('male', 'female'):
    rig = Rig(f'body-palm-{sex}', Path(__file__).resolve().parents[2] / 'assets/3d/rigs')
    areas = muscles.areas(rig)
    body = {'p': np.round(rig.rest, 5).ravel().tolist(), 't': rig.tri.ravel().tolist(),
            'a': {name: np.nonzero(found)[0].tolist() for name, found in areas.items()}}
    (out / f'{sex}.json').write_text(json.dumps(body))
