"""Says what changed in the 3D exercises since the commit the app uses. Changes nothing.

Usage: python3 -I tool/moves_news.py <upstream-clone>
"""
import json, re, subprocess, sys
from pathlib import Path

clone, root = sys.argv[1], Path(__file__).resolve().parent.parent
ours = re.search(r'^COMMIT = "(\w+)"', (root / "tool/make_manifest.py").read_text(), re.M)[1]


def git(*args):
    return subprocess.run(["git", "-C", clone, *args], capture_output=True, text=True, check=True).stdout


git("fetch", "--quiet", "origin", "HEAD")
new = git("rev-parse", "FETCH_HEAD").strip()
changed = git("diff", "--name-only", "--no-renames", ours, new).splitlines()
before, after = ({e["id"] for e in json.loads(git("show", f"{at}:data/catalog.json"))} for at in (ours, new))
clips = [path.removeprefix("data/clips/") for path in changed if path.startswith("data/clips/")]
# A clip is named after its exercise, and the longest name that fits is the right one.
moved = {max((i for i in after if clip.startswith(f"{i}-")), key=len, default=None) for clip in clips} - {None}
shipped = {e["id"] for plan in (root / "assets/plans").glob("*.json")
           for routine in json.loads(plan.read_text())["routines"] for e in routine["exercises"]}


def show(title, names):
    print(f"{title}: {len(names)}", *sorted(names), sep="\n  ")


print(f"The app has {ours[:7]}, the newest is {new[:7]}.")
print(git("log", "--format=  %ad %s", "--date=short", f"{ours}..{new}").rstrip())
show("Taken away (people may have these in their training: keep them)", before - after)
show("New exercises", after - before)
show("Moves changed, in the ready plans", moved & shipped & before)
print(f"Moves changed, in all: {len(moved & before)}")
show("Licences, player and code", [p for p in changed if re.search(r"LICENSE|PROVENANCE|^android/player/src/main", p)])
