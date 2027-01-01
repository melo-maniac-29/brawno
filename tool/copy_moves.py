"""Makes the folder with our own copy of the 3D files, each checked against assets/manifest.json.

Usage: python3 -I tool/copy_moves.py <upstream-clone> <new-folder>
Then, from inside <new-folder>, so that nothing else goes along:
    wrangler pages deploy . --project-name brawno-moves --branch main
A deploy replaces everything: keep the folders of older numbers, which older apps still read.
"""
import hashlib, json, shutil, sys
from pathlib import Path

clone, out = Path(sys.argv[1]), Path(sys.argv[2])
assets = Path(__file__).resolve().parent.parent / "assets"
manifest = json.loads((assets / "manifest.json").read_text())
folder = out / manifest["base"].rstrip("/").rsplit("/", 1)[1]
for path, expected in manifest["files"].items():
    source = (assets / "3d" if path in manifest["bundled"] else clone / "data") / path
    assert hashlib.sha256(source.read_bytes()).hexdigest() == expected["sha256"], f"{path} is another file"
    (folder / path).parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, folder / path)
shutil.copyfile(clone / "LICENSE", folder / "LICENSE.txt")
shutil.copyfile(clone / "data/equipment/gym3d-LICENSE.txt", folder / "gym3d-LICENSE.txt")
(out / "_headers").write_text("/*\n  Cache-Control: public, max-age=31536000, immutable\n  X-Content-Type-Options: nosniff\n")
(out / "404.html").write_text("<!doctype html><title>Not found</title>Not found")
print(len(manifest["files"]), "files")
