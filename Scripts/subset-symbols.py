#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Writes DejaVuSans-Symbols.ttf: the symbols of DejaVu Sans that no bundled Liberation font has.

    subset-symbols.py DejaVuSans.ttf FONTS_DIRECTORY        (needs fonttools 4.69.1)

It must hold no letters, digits or spaces. VectorKit draws a whole line in the fallback font when that font
has all of the line's characters, so with the full DejaVu Sans one ★ would change the font of the text around it.
"""
import pathlib
import sys
import unicodedata

from fontTools import subset
from fontTools.ttLib import TTFont

source, directory = sys.argv[1], pathlib.Path(sys.argv[2])
liberation = set()
for path in directory.glob("Liberation*.ttf"):
    liberation |= set(TTFont(path).getBestCmap())

font = TTFont(source, recalcTimestamp=False)
symbols = [
    code for code in font.getBestCmap()
    if 0x2010 <= code < 0x2C00 and code not in liberation and unicodedata.category(chr(code))[0] not in "CMZ"
]
options = subset.Options(layout_features=[], hinting=False, name_IDs=[0, 1, 2, 3, 4, 5, 6, 13, 14], notdef_outline=True)
subsetter = subset.Subsetter(options)
subsetter.populate(unicodes=symbols)
subsetter.subset(font)
names = {1: "DejaVu Sans Symbols", 3: "DejaVu Sans Symbols 2.37", 4: "DejaVu Sans Symbols", 6: "DejaVuSans-Symbols"}
for record in font["name"].names:
    if record.nameID in names:
        record.string = names[record.nameID]
font.save(directory / "DejaVuSans-Symbols.ttf")
print(f"Wrote {len(symbols)} symbols.")
