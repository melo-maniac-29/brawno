"""Writes assets/catalog.json and assets/manifest.json from a clone of the upstream exercises.

Usage: python3 -I tool/make_manifest.py <upstream-clone>
The clone must be at COMMIT.
"""
import hashlib, json, re, struct, subprocess, sys
from pathlib import Path

COMMIT = "bb23e63eb1ffb52d192842584e12abadb783ffe4"
BASE = f"https://raw.githubusercontent.com/cihataykas/talktofit-3d-exercises/{COMMIT}/data/"

clone = Path(sys.argv[1])
data, assets = clone / "data", Path(__file__).resolve().parent.parent / "assets"
head = subprocess.run(["git", "-C", clone, "rev-parse", "HEAD"], capture_output=True, text=True, check=True).stdout.strip()
assert head == COMMIT, f"clone is at {head}, not {COMMIT}"
dirty = subprocess.run(["git", "-C", clone, "status", "--porcelain", "--", "data"], capture_output=True, text=True, check=True).stdout
assert not dirty, "the data in the clone was changed"

# The names are written in sentence case. These words keep their capitals: names of people and
# places, brands, letters that stand for a shape, and abbreviations.
CAPITALS = {
    "Arnold", "Bayesian", "Bradford", "Bulgarian", "Copenhagen", "Cossack", "Cuban", "Jefferson",
    "Meadows", "Nordic", "Pallof", "Pendlay", "Pilates", "Roman", "Romanian", "Russian", "Smith",
    "Spiderman", "Superman", "Supermans", "Tate", "Thomas", "Turkish", "Yates", "Zercher", "Zottman",
    "VersaClimber", "EZ", "JM", "RKC", "B", "I", "L", "T", "V", "W", "Y", "Z",
}

def sentence(name):
    """"Chest-Supported T-Bar Row" becomes "Chest-supported T-bar row"."""

    def word(found):
        text = found[0]
        keep = found.start() == 0 or text.removesuffix("'s") in CAPITALS
        return text if keep else text.lower()

    written = re.sub(r"[^\W\d_]+(?:['’][a-z]+)?", word, name)
    return written.replace("Hammer strength", "Hammer Strength")

def write(name, value):
    (assets / name).write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

catalog = json.loads((data / "catalog.json").read_bytes())
assert len(catalog) == len({e["id"] for e in catalog}) == 680, "expected 680 unique exercises"

files = {}

def need(path):
    if path not in files:
        content = (data / path).read_bytes()
        files[path] = {"size": len(content), "sha256": hashlib.sha256(content).hexdigest()}
    return path

def clip_files(exercise, sex):
    clip_path = f"clips/{exercise}-{sex}.bin"
    clip = (data / clip_path).read_bytes()
    assert clip[:4] == b"TTF1", clip_path
    header = json.loads(clip[8:struct.unpack("<I", clip[4:8])[0]])
    gear = {header.get("stationary"), header.get("prop"), *header.get("rigid", [])}
    gear |= {piece[0] for piece in header.get("pieces", [])}
    paths = ["catalog.json", clip_path, f"skins/{sex}.jpg"]
    for folder, names in (("rigs", [header["rig"]]), ("equipment", sorted(filter(None, gear)))):
        paths += [f"{folder}/{name}.{kind}" for name in names for kind in ("json", "bin")]
    return [need(path) for path in paths]

clips = {e["id"]: {sex: clip_files(e["id"], sex) for sex in ("male", "female")} for e in catalog}

write("catalog.json", [
    {
        "id": e["id"],
        "name": sentence(e["name"]),
        "muscles": [{"name": m["name"], "share": m["share"]} for m in e["muscles"]],
        "mistakes": [{"id": m["id"], "label": m["label"]} for m in e["mistakes"]],
    }
    for e in catalog
])
write("manifest.json", {"base": BASE, "files": files, "clips": clips})
print(len(catalog), "exercises,", len(files), "files,", round(sum(f["size"] for f in files.values()) / 1e6, 1), "MB")
