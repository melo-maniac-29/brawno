#!/usr/bin/env python3
"""Cuts Bricolage Grotesque to the two files the app carries.

    pip install fonttools
    tool/cut_font.py "BricolageGrotesque[opsz,wdth,wght].ttf"

The whole font is 408 KB with three axes. The app needs the words (weights 400 to 800) and one narrow heavy
cut for names and figures, in Latin letters: 183 KB together.
"""
import os
import sys

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

src = sys.argv[1]
out = os.path.join(os.path.dirname(__file__), '..', 'assets', 'fonts')
# Latin with its marks, punctuation, money and arrows.
keep = [c for c in TTFont(src).getBestCmap() if c < 0x250 or 0x2C0 <= c < 0x370 or 0x2000 <= c < 0x2300]

for name, limits in [
    ('Bricolage.ttf', {'wght': (400, 800), 'opsz': 16, 'wdth': 100}),
    ('BricolageTight.ttf', {'wght': 800, 'opsz': 96, 'wdth': 78}),
]:
    path = os.path.join(out, name)
    instancer.instantiateVariableFont(TTFont(src), limits).save(path)
    font = TTFont(path)
    options = subset.Options()
    options.layout_features = ['kern', 'tnum', 'pnum', 'ccmp', 'locl', 'mark', 'mkmk']
    options.notdef_outline = True
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=keep)
    cutter.subset(font)
    font.save(path)
    print(name, os.path.getsize(path))
