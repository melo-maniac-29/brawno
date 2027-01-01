"""Writes assets/catalog.json and assets/manifest.json from a clone of the upstream exercises.

Usage: python3 -I tool/make_manifest.py <upstream-clone> [commit of ours to compare with, HEAD if left out]
The clone must be at COMMIT. The exercises that tool/motions adds are read from assets/3d, and all
their files are listed as "bundled": the app takes them from itself instead of downloading them.
"""
import hashlib, json, re, struct, subprocess, sys
from pathlib import Path

COMMIT = "45de7f1d4e24923b362b12ef782e120f979503ff"
# Our own copy of the files, made by tool/copy_moves.py. Older apps go on reading the number they were built with, so
# other files get the next number.
BASE = "https://brawno-moves.pages.dev/2/"

clone = Path(sys.argv[1])
data, assets = clone / "data", Path(__file__).resolve().parent.parent / "assets"
bundled = assets / "3d"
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

# The app writes no slash between words.
RENAMED = {
    "arm-circles-front-back": "Arm circles, front and back",
    "pendulum-squat-v-squat": "Pendulum squat or V-squat",
    "sled-push-pull": "Sled push and pull",
}

def write(name, value):
    (assets / name).write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

catalog = json.loads((data / "catalog.json").read_bytes())
assert len(catalog) == len({e["id"] for e in catalog}) == 685, "expected 685 unique exercises"
ours = json.loads((bundled / "catalog.json").read_bytes())
assert ours[:685] == catalog, "assets/3d was built from another catalogue"
catalog = ours
assert len(catalog) == len({e["id"] for e in catalog}), "an id is taken"

def read(path):
    ours = bundled / path
    if not ours.exists():
        return (data / path).read_bytes()
    # A file that the source has too has to be the same, or its own exercises would change.
    assert path == "catalog.json" or not (data / path).exists() or (data / path).read_bytes() == ours.read_bytes(), path
    return ours.read_bytes()

files = {}

def need(path):
    if path not in files:
        content = read(path)
        files[path] = {"size": len(content), "sha256": hashlib.sha256(content).hexdigest()}
    return path

def clip_files(exercise, sex):
    clip_path = f"clips/{exercise}-{sex}.bin"
    clip = read(clip_path)
    assert clip[:4] == b"TTF1", clip_path
    header = json.loads(clip[8:struct.unpack("<I", clip[4:8])[0]])
    gear = {header.get("stationary"), header.get("prop"), *header.get("rigid", [])}
    gear |= {piece[0] for piece in header.get("pieces", [])}
    paths = ["catalog.json", clip_path, f"skins/{sex}.jpg"]
    for folder, names in (("rigs", [header["rig"]]), ("equipment", sorted(filter(None, gear)))):
        paths += [f"{folder}/{name}.{kind}" for name in names for kind in ("json", "bin")]
    return [need(path) for path in paths]

clips = {e["id"]: {sex: clip_files(e["id"], sex) for sex in ("male", "female")} for e in catalog}

# Filter labels describe the demonstrated variation, primary load first. Ignore
# anonymous set meshes (including floors) and count a wall as no special gear.
# Review by id when a prop is baked into a set or the station is ambiguous.
EXCEPTIONS = {
    "belt-squat": ["Machine"],
    "reverse-hack-squat": ["Machine"],
    "machine-goblet-sissy-squat": ["Dumbbells", "Machine"],
    "hamstring-curl": ["Machine"],
    "nordic-hamstring-curl": ["Foot anchor"],
    "eccentric-nordic-assisted": ["Foot anchor", "Bands"],
    "barbell-rack-pull": ["Barbell", "Rack"],
    "assisted-pistol-squat": ["Rack"],
    "back-extension": ["Back extension bench"],
    "b-stance-back-extension": ["Back extension bench"],
    "machine-45-degree-back-extension": ["Back extension bench"],
    "dumbbell-back-extension": ["Dumbbells", "Back extension bench"],
    "reverse-hyperextension": ["Machine"],
    "roman-chair-45-degree-side-bend": ["Back extension bench"],
    "bodyweight-donkey-calf-raise": ["Step or box"],
    "straight-bar-bench-mid-row": ["Cable"],
    "broomstick-pass-throughs": ["Other"],
    "wrist-roller": ["Other"],
    "meadows-row": ["Barbell", "Landmine"],
    "chest-supported-t-bar-row": ["Machine"],
    "inverted-row": ["Rack"],
    "weighted-pull-ups": ["Pull-up bar", "Weight plate"],
    "machine-assisted-pull-up": ["Machine"],
    "foot-assisted-pull-up": ["Pull-up bar", "Step or box"],
    "towel-hang": ["Pull-up bar", "Towel"],
    "weighted-parallel-bar-straight-leg-raise": ["Dip bars", "Weight plate"],
    "captains-chair-knee-raise": ["Other"],
    "pallof-press": ["Bands"],
    "wall-ball": ["Medicine ball"],
    "jump-rope": ["Jump rope"],
    "2-to-1-landing": ["Step or box"],
    "abdominals-stretch-variation-one": ["Foam roller"],
    "steady-state-ride": ["Bike"],
    "upright-stationary-bike": ["Bike"],
    "elliptical": ["Machine"],
    "arc-trainer": ["Machine"],
    "versaclimber": ["Machine"],
    "ski-erg": ["Machine"],
    "battle-ropes": ["Battle ropes"],
}
assert EXCEPTIONS.keys() <= clips.keys()

def equipment(id):
    if id in EXCEPTIONS:
        return EXCEPTIONS[id]
    gear = {Path(p).stem for paths in clips[id].values() for p in paths if p.startswith("equipment/")}
    tags = []
    if id.startswith("suspension-"):
        return ["Suspension trainer"]
    if "cable" in id or "gym-cable-column-3" in gear:
        tags.append("Cable")
    elif "smith-machine" in id:
        tags.append("Smith machine")
    elif ("machine" in id or "lever-" in id or any(
        g.startswith("gym-") and "bench" not in g for g in gear
    )):
        tags.append("Machine")
    elif "dumbbell" in id or any("dumbbell" in g for g in gear):
        tags.append("Dumbbells")
    elif "kettlebell" in id or any("kettlebell" in g for g in gear):
        tags.append("Kettlebell")
    elif "landmine" in id:
        tags.extend(["Barbell", "Landmine"])
    elif gear & {"bar", "bar-light", "bar-heavy", "bar-empty", "cambered"}:
        tags.append("Barbell")
    elif "ez" in gear:
        tags.append("EZ bar")
    elif "trapbar" in gear:
        tags.append("Trap bar")
    elif gear & {"plate-front", "pinch-plate"}:
        tags.append("Weight plate")
    elif "medball" in gear or "medicine-ball" in id:
        tags.append("Medicine ball")
    elif "pull-up" in id or id.startswith("hanging-") or id in {
        "chin-ups", "dead-hang", "muscle-up", "toes-to-bar"
    }:
        tags.append("Pull-up bar")
    elif "parallel-bar" in id or "dip-bar" in id:
        tags.append("Dip bars")
    elif "cycling" in id:
        tags.append("Bike")
    elif "swim" in id:
        tags.append("Pool")
    for keyword, tag in [
        ("band", "Bands"), ("backpack", "Backpack"), ("towel", "Towel"),
        ("stability-ball", "Stability ball"), ("slider", "Sliders"),
        ("foam-roller", "Foam roller"), ("sled-", "Sled"),
    ]:
        if keyword in id:
            tags.append(tag)
    # Integrated seats on press machines do not need a separate bench.
    if "Machine" in tags:
        return tags
    if any("bench" in g for g in gear) or any(k in id for k in (
        "bulgarian", "bench-", "incline-push-up", "hip-thrust",
    )) or id in {
        "dumbbell-leg-curl", "lying-single-arm-lateral-raise", "prone-y-t-raises",
        "dumbbell-lying-single-arm-rear-lateral-raise",
        "seated-calf-raise", "decline-push-up", "bodyweight-elevated-push-up",
        "dumbbell-feet-elevated-glute-bridge", "single-arm-incline-lateral-raise",
        "dumbbell-incline-front-raise", "dumbbell-laying-reverse-fly", "anti-gravity-press",
        "spider-curl", "dumbbell-single-arm-row", "kettlebell-single-arm-row",
        "chest-supported-dumbbell-row", "dumbbell-incline-row-elbows-in", "seal-row",
        "lying-cambered-barbell-row", "copenhagen-plank", "thomas-test-hip-extension",
        "seated-hip-rotation-range-test", "neck-curl", "neck-extension",
    }:
        tags.append("Bench")
    if "box" in id.split("-") or any(k in id for k in ("step-up", "step-down", "deficit", "spinal-jefferson-curl")) or id in {
        "kettlebell-calf-raise", "bent-knee-soleus-raise",
        "heel-elevated-dumbbell-front-squat", "front-foot-elevated-split-squat",
        "single-leg-standing-calf-raise", "dumbbell-single-leg-calf-raise", "eccentric-calf-lowers",
    }:
        tags.append("Step or box")
    return tags or ["No equipment"]

# What the source calls a mistake but is wrong for that exercise: a truer label for what its 3D shows,
# or None to leave it out. Only the exercises of our plans were read for this.
MISTAKES = {
    # Curling the hips up lifts the lower back. What is shown is the arch on the way down.
    "reverse-crunch": {"arch": "Lower back arches"},
    # The heels are meant to rise, but only once one stands.
    "squat-to-calf-raise": {"heels": "Heels come up in the squat"},
    # The back is round when one bends to the toes.
    "bodyweight-squat-to-stand": {"back": "Back rounds in the squat"},
    # It starts standing, so there is no low start.
    "bodyweight-deadlift": {"squat": "Squatting instead of hinging"},
    # Nothing is pressed here.
    "reverse-pec-deck": {"bent": "Elbows bend too much"},
    # Made for standing: nobody leans away lying on the side.
    "bodyweight-hip-abduction": {"side": None},
    # The plans say to go only as low as is comfortable.
    "wall-sit": {"high": None},
    "cossack-squat": {"half": None},
    # How far someone gets in a stretch is not a mistake, and a held one has no reps.
    "90-90-hip-switches": {"half": None},
    "frog-rock-backs": {"half": None},
    "half-kneeling-hip-flexor-rock": {"half": None},
    "open-book-rotation": {"half": None},
    "pilates-mermaid": {"half": None, "tempo": None},
    "quadruped-thoracic-rotation": {"half": None},
    "standing-wall-shoulder-opening-stretch": {"half": None, "tempo": None},
    "worlds-greatest-stretch": {"half": None},
}
assert MISTAKES.keys() <= clips.keys()

# Said more plainly than the source says it.
PLAINER = {"Elbows flare out": "Elbows point out to the sides", "Rushing the reps": "Going too fast"}

def mistakes(e):
    ours = MISTAKES.get(e["id"], {})
    assert ours.keys() <= {m["id"] for m in e["mistakes"]}, e["id"]
    labels = {m["id"]: ours.get(m["id"], m["label"]) for m in e["mistakes"]}
    return [{"id": id, "label": PLAINER.get(label, label)} for id, label in labels.items() if label]

write("catalog.json", [
    {
        "id": e["id"],
        "name": RENAMED.get(e["id"]) or sentence(e["name"]),
        "equipment": equipment(e["id"]),
        "muscles": [{"name": m["name"], "share": m["share"]} for m in e["muscles"]],
        "mistakes": mistakes(e),
    }
    for e in catalog
])
shipped = sorted(p.relative_to(bundled).as_posix() for p in bundled.rglob("*") if p.is_file() and not p.name.startswith("."))
assert set(shipped) <= files.keys(), "assets/3d holds a file that no exercise uses"
write("manifest.json", {"base": BASE, "files": files, "bundled": shipped, "clips": clips})
print(len(catalog), "exercises,", len(files), "files,", round(sum(f["size"] for f in files.values()) / 1e6, 1), "MB")

# Whose pictures to make again: the exercises with a file that is not as it was. A new skin alone does not count.
since = sys.argv[2] if len(sys.argv) > 2 else "HEAD"
was = json.loads(subprocess.run(["git", "-C", assets, "show", f"{since}:assets/manifest.json"], capture_output=True, text=True, check=True).stdout)["files"]
stale = [id for id, sexes in clips.items() if any(was.get(p) != files[p] for paths in sexes.values() for p in paths if not p.startswith(("catalog", "skins/")))]
if stale:
    print(len(stale), "with other files than at", since + ":", *stale)
