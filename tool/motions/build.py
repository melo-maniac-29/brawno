"""Builds the movements of z_brawno.py and writes their 3D files to assets/3d, which ships in the app.

Usage: python3 tool/motions/build.py <upstream-clone> <work-folder>
Needs numpy, the same Python runs the upstream motion tool. The clone must be at COMMIT and is not
changed: the work folder (new or empty, outside the repository) gets its own copy, which is then what
tool/thumbs renders the pictures from. Run tool/make_manifest.py afterwards.
"""
import json, os, shutil, struct, subprocess, sys
from pathlib import Path

COMMIT = "bb23e63eb1ffb52d192842584e12abadb783ffe4"
HERE = Path(__file__).resolve().parent
OUT = HERE.parent.parent / "assets" / "3d"

clone, work = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
assert not work.exists() or not any(work.iterdir()), f"{work} is not empty"
run = lambda *command, **kw: subprocess.run(command, check=True, **kw)
run("git", "clone", "-q", "--no-checkout", str(clone), str(work))
run("git", "-C", str(work), "checkout", "-q", COMMIT)
data = work / "data"
catalog = json.loads((data / "catalog.json").read_bytes())
shutil.copy(HERE / "z_brawno.py", work / "motions" / "sets")
# GOOD=1: no wrong forms. The upstream build rewrites the catalogue; only our entries are taken from it.
built = run(sys.executable, "motions/build.py", "set:z_brawno", cwd=work, env={**os.environ, "GOOD": "1"},
            capture_output=True, text=True).stdout
print(built)
assert "FAIL" not in built, "a movement could not be built"
ours = [e for e in json.loads((data / "catalog.json").read_bytes()) if e.pop("set") == "z_brawno"]
for entry in ours:
    entry["name"] = entry["name"].replace("'", "’")
merged = catalog + ours
assert len(merged) == len({e["id"] for e in merged}), "an id is taken"
(data / "catalog.json").write_text(json.dumps(merged, separators=(",", ":")), encoding="utf-8")

paths = {"catalog.json"}
for entry in ours:
    for sex in ("male", "female"):
        clip_path = f"clips/{entry['id']}-{sex}.bin"
        clip = (data / clip_path).read_bytes()
        header = json.loads(clip[8:struct.unpack("<I", clip[4:8])[0]])
        gear = {header.get("stationary"), header.get("prop"), *header.get("rigid", [])}
        gear |= {piece[0] for piece in header.get("pieces", [])}
        paths |= {clip_path, f"skins/{sex}.jpg"}
        paths |= {f"equipment/{name}.{kind}" for name in gear - {None} for kind in ("json", "bin")}
        paths |= {f"rigs/{header['rig']}.{kind}" for kind in ("json", "bin")}

shutil.rmtree(OUT, ignore_errors=True)
for path in sorted(paths):
    (OUT / path).parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(data / path, OUT / path)
print(len(ours), "movements,", len(paths), "files,", round(sum((OUT / p).stat().st_size for p in paths) / 1e6, 1), "MB")
