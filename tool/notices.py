#!/usr/bin/env python3
"""Writes assets/licences/native.txt: the notices of what Flutter does not collect by itself.

Flutter lists the Dart packages and its own engine. This adds the Rust crates in the app's library and
the Android libraries. Run from anywhere, after a Rust dependency changes; with --check it only says
whether the file is up to date.
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'assets/licences/native.txt'

# What `./gradlew app:dependencies --configuration releaseRuntimeClasspath` lists, besides Flutter.
# All Apache License 2.0. Look again when an Android dependency changes.
ANDROID = [
    'AndroidX (Activity, Annotation, Arch Core, Collection, Concurrent, Core, CustomView, ExifInterface, '
    'Fragment, Interpolator, Lifecycle, Loader, Media, ProfileInstaller, SavedState, Startup, Tracing, '
    'VersionedParcelable, ViewPager, Window), Copyright The Android Open Source Project',
    'Kotlin standard library and coroutines, Copyright JetBrains s.r.o. and contributors',
    'JetBrains annotations, Copyright JetBrains s.r.o.',
    'Gson, Copyright Google Inc.',
    'Guava ListenableFuture, Copyright The Guava Authors',
    'Error Prone annotations, Copyright The Error Prone Authors',
    'JSpecify, Copyright The JSpecify Authors',
    'ReLinker, Copyright KeepSafe Software Inc.',
    'Material Icons, Copyright Google Inc.',
    'Firebase Android SDK (Cloud Messaging and Installations) and Google Data Transport, only in a build with '
    'messages through Google, Copyright Google LLC',
]

MIT = """MIT License

Copyright (c) {who}

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
associated documentation files (the "Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the
following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial
portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT
LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN
NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."""


def crates():
    """The crates compiled into the Android library: not build tools, macros or our own."""
    data = json.loads(subprocess.check_output(
        ['cargo', 'metadata', '--manifest-path', str(ROOT / 'rust/Cargo.toml'), '--format-version', '1',
         '--locked', '--filter-platform', 'aarch64-linux-android']))
    packages = {p['id']: p for p in data['packages']}
    nodes = {n['id']: n for n in data['resolve']['nodes']}
    seen, todo = set(), [data['resolve']['root']]
    while todo:
        here = todo.pop()
        if here in seen:
            continue
        seen.add(here)
        for dep in nodes[here]['deps']:
            normal = any(kind['kind'] is None for kind in dep['dep_kinds'])
            macro = any('proc-macro' in t['kind'] for t in packages[dep['pkg']]['targets'])
            if normal and not macro:
                todo.append(dep['pkg'])
    return sorted((packages[i] for i in seen if packages[i]['source']), key=lambda p: (p['name'], p['version']))


def licence_of(crate):
    """Its licence file, the MIT one where there is a choice, and its NOTICE file if it has one."""
    folder = Path(crate['manifest_path']).parent
    files = sorted(f for f in folder.iterdir() if f.is_file())
    licences = [f for f in files if f.name.upper().startswith(('LICENSE', 'LICENCE', 'COPYING'))]
    chosen = next((f for f in licences if 'MIT' in f.name.upper()), licences[0] if licences else None)
    if chosen is None:
        if 'MIT' not in (crate['license'] or ''):
            sys.exit(f"{crate['name']} has no licence file: add its notice here")
        who = ', '.join(crate['authors']) or f"the {crate['name']} authors"
        return MIT.format(who=who.split(' <')[0])
    text = [chosen.read_text(errors='replace').strip()]
    text += [f.read_text(errors='replace').strip() for f in files if f.name.upper().startswith('NOTICE')]
    return '\n\n'.join(text)


def notices():
    by_text = {}
    for crate in crates():
        by_text.setdefault(licence_of(crate), []).append(f"{crate['name']} {crate['version']} (Rust)")
    entries = [(names, text) for text, names in by_text.items()]
    entries.append((['Rust standard library'], MIT.format(who='The Rust Project Contributors')))
    entries.append((['SQLite'], 'SQLite is in the public domain. https://sqlite.org/copyright.html'))
    apache = next(Path(c['manifest_path']).parent for c in crates() if c['name'] == 'serde') / 'LICENSE-APACHE'
    entries.append((['Android libraries'], '\n'.join(ANDROID) + '\n\n' + apache.read_text().strip()))
    entries.append((['Google Play services libraries'],
                    'Only in a build with online features, for signing in, the Drive backup and messages. Copyright '
                    'Google LLC, under the Android Software Development Kit License. '
                    'https://developer.android.com/studio/terms'))
    desugar = (ROOT / 'tool/licences/GPL-2.0-with-classpath-exception.txt').read_text().strip()
    entries.append((['desugar_jdk_libs'],
                    'Java library desugaring. Source: https://github.com/google/desugar_jdk_libs\n\n' + desugar))
    # A line of equals signs between entries, the names on the first line of each.
    return '\n=====\n'.join('; '.join(names) + '\n' + text for names, text in entries) + '\n'


text = notices()
if '--check' in sys.argv:
    if not OUT.exists() or OUT.read_text() != text:
        sys.exit('assets/licences/native.txt is out of date: run python3 tool/notices.py')
else:
    OUT.write_text(text)
