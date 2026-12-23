#!/usr/bin/env python3
"""Gives DM Sans digits of even width, so running numbers don't jitter.

    python3 Design/even_digits.py <folder with DMSans-Regular.ttf and so on> <output folder>

DM Sans has no such digits of its own. This adds a copy of each, centred in the same width, and the
OpenType feature "tnum" that switches to them. Its licence, the SIL Open Font License, allows that.
Needs: pip install fonttools
"""
import sys
from copy import deepcopy
from pathlib import Path

from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

DIGITS = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]


def even(font):
    glyphs, widths = font.getGlyphSet(), font["hmtx"]
    # A narrow "1" would make all others tight, so it doesn't count.
    wide = [widths[name][0] for name in DIGITS if name != "one"]
    width = round(sum(wide) / len(wide)) + 6
    for name in DIGITS:
        shape, pen = DecomposingRecordingPen(glyphs), TTGlyphPen(None)
        glyphs[name].draw(shape)
        shift = round((width - widths[name][0]) / 2)
        shape.replay(TransformPen(pen, (1, 0, 0, 1, shift, 0)))
        glyph = pen.glyph()
        font.setGlyphOrder(font.getGlyphOrder() + [f"{name}.tf"])
        font["glyf"].glyphs[f"{name}.tf"] = glyph
        glyph.recalcBounds(font["glyf"])
        widths[f"{name}.tf"] = (width, glyph.xMin)
    kept = deepcopy(font["GSUB"].table)
    addOpenTypeFeaturesFromString(font, f"feature tnum {{ sub [{' '.join(DIGITS)}] by [{' '.join(d + '.tf' for d in DIGITS)}]; }} tnum;")
    fresh = font["GSUB"].table
    lookup = fresh.LookupList.Lookup[fresh.FeatureList.FeatureRecord[0].Feature.LookupListIndex[0]]
    kept.LookupList.Lookup.append(lookup)
    kept.LookupList.LookupCount = len(kept.LookupList.Lookup)
    record = fresh.FeatureList.FeatureRecord[0]
    record.Feature.LookupListIndex = [len(kept.LookupList.Lookup) - 1]
    kept.FeatureList.FeatureRecord.append(record)
    kept.FeatureList.FeatureCount = len(kept.FeatureList.FeatureRecord)
    for script in kept.ScriptList.ScriptRecord:
        for language in [script.Script.DefaultLangSys] + [r.LangSys for r in script.Script.LangSysRecord]:
            if language:
                language.FeatureIndex.append(kept.FeatureList.FeatureCount - 1)
                language.FeatureCount = len(language.FeatureIndex)
    font["GSUB"].table = kept


def main():
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    target.mkdir(parents=True, exist_ok=True)
    for file in sorted(source.glob("DMSans-*.ttf")):
        font = TTFont(file)
        even(font)
        font.save(target / file.name)
        print(file.name)


if __name__ == "__main__":
    main()
