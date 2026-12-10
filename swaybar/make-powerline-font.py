"""Generate PowerlineSeparator.ttf with FontTools."""

from math import sqrt
from sys import argv

from fontTools.fontBuilder import FontBuilder
from fontTools.misc.timeTools import timestampSinceEpoch
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.ttGlyphPen import TTGlyphPen

family = "Swaybar Powerline"
font = FontBuilder(1000, isTTF=True)
font.setupGlyphOrder([".notdef", "separator"])
font.setupCharacterMap({0xE0B6: "separator"})

# At 10 pt, 75 font units make one logical pixel in Swaybar.
ascent = 12 * 75
descent = 9 * 75
advance = 8 * 75
right_edge = advance + 75  # Overlap the adjacent block by one logical pixel.

# A half ellipse meets the top and bottom of the block with horizontal tangents.
center = (ascent - descent) / 2
radius_y = (ascent + descent) / 2
quarter_arc = 4 * (sqrt(2) - 1) / 3
handle_x = advance * quarter_arc
handle_y = radius_y * quarter_arc

separator = TTGlyphPen(None)
outline = Cu2QuPen(separator, max_err=1)
outline.moveTo((advance, ascent))
outline.lineTo((right_edge, ascent))
outline.lineTo((right_edge, -descent))
outline.lineTo((advance, -descent))
outline.curveTo((advance - handle_x, -descent), (0, center - handle_y), (0, center))
outline.curveTo((0, center + handle_y), (advance - handle_x, ascent), (advance, ascent))
outline.closePath()

font.setupGlyf({".notdef": TTGlyphPen(None).glyph(), "separator": separator.glyph()})
font.setupHorizontalMetrics({".notdef": (advance, 0), "separator": (advance, 0)})
font.setupHorizontalHeader(ascent=ascent, descent=-descent)
font.setupNameTable({
    "familyName": family,
    "styleName": "Regular",
    "uniqueFontIdentifier": family,
    "fullName": family,
    "psName": "SwaybarPowerline",
})
font.setupOS2(
    sTypoAscender=ascent, sTypoDescender=-descent,
    usWinAscent=ascent, usWinDescent=descent, fsType=0,
)
font.setupPost()
head = font.font["head"]
head.created = head.modified = timestampSinceEpoch(0)
font.font.recalcTimestamp = False

font.save(argv[1])
