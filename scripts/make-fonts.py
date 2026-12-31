"""Create Obsidian's three PETSCII/ISO VERA faces from BESCII and geometric glyphs."""
from pathlib import Path
import subprocess
import sys
import unicodedata

from PIL import Image, ImageDraw, ImageFont

# Character identities from Unicode L2/25-037, page 3. The bitmaps are independent.
GRAPHICS = (
    0x2500, 0x2660, 0x1fb72, 0x1fb78, 0x1fb77, 0x1fb76, 0x1fb7a, 0x1fb71,
    0x1fb74, 0x256e, 0x2570, 0x256f, 0x1fb7c, 0x2572, 0x2571, 0x1fb7d,
    0x1fb7e, 0x2022, 0x1fb7b, 0x2665, 0x1fb70, 0x256d, 0x2573, 0x25cb,
    0x2663, 0x1fb75, 0x2666, 0x253c, 0x1fb8c, 0x2502, 0x03c0, 0x25e5,
)
BLOCKS = (
    0xa0, 0x258c, 0x2584, 0x2594, 0x2581, 0x258f, 0x2592, 0x2595,
    0x1fb8f, 0x25e4, 0x1fb87, 0x251c, 0x2597, 0x2514, 0x2510, 0x2582,
    0x250c, 0x2534, 0x252c, 0x2524, 0x258e, 0x258d, 0x1fb88, 0x1fb82,
    0x1fb83, 0x2583, 0x1fb7f, 0x2596, 0x259d, 0x2518, 0x2598, 0x259a,
)


def petscii(shifted):
    codepoints = [0] * 256
    codepoints[0x20:0x60] = range(0x20, 0x60)
    codepoints[0x5c], codepoints[0x5e], codepoints[0x5f] = 0xa3, 0x2191, 0x2190
    codepoints[0x60:0x80] = GRAPHICS
    codepoints[0xa0:0xc0] = BLOCKS
    if shifted:
        codepoints[0x41:0x5b] = range(ord("a"), ord("z") + 1)
        codepoints[0x61:0x7b] = range(ord("A"), ord("Z") + 1)
        codepoints[0x7e], codepoints[0x7f] = 0x1fb96, 0x1fb98
        codepoints[0xa9], codepoints[0xba] = 0x1fb99, 0x2713
    codepoints[0xc0:0xe0] = codepoints[0x60:0x80]
    codepoints[0xe0:0xff] = codepoints[0xa0:0xbf]
    codepoints[0xff] = codepoints[0x7e]
    return codepoints


def iso():
    return [
        ord(bytes([code]).decode("iso8859_15")) if 0x20 <= code < 0x7f
        or (code >= 0xa0 and code != 0xad) else 0
        for code in range(256)
    ]


def geometric(code):
    if 0x1fb70 <= code <= 0x1fb75:
        return bytes([0x40 >> (code - 0x1fb70)] * 8)
    if 0x1fb76 <= code <= 0x1fb7b:
        return bytes(0xff if y == code - 0x1fb75 else 0 for y in range(8))
    if 0x1fb7c <= code <= 0x1fb7f:
        side, row = [(0x80, 7), (0x80, 0), (1, 0), (1, 7)][code - 0x1fb7c]
        return bytes(0xff if y == row else side for y in range(8))
    if code in (0x1fb82, 0x1fb83):
        thickness = code - 0x1fb80
        return bytes([0xff] * thickness + [0] * (8 - thickness))
    if code in (0x1fb87, 0x1fb88):
        return bytes([(1 << (code - 0x1fb85)) - 1] * 8)
    if code == 0x1fb98:
        return bytes(0xff >> y for y in range(8))
    if code == 0x1fb99:
        return bytes((0xff << y) & 0xff for y in range(8))
    if code == 0x2591:
        return bytes(0x88 if y % 4 == 0 else 0x22 if y % 4 == 2 else 0 for y in range(8))
    return None


def character_coverage(source):
    if sys.platform == "win32":
        from fontTools.ttLib import TTFont
        with TTFont(source) as face:
            return set(face.getBestCmap())
    charset = subprocess.check_output(["fc-query", "--format=%{charset}", source], text=True)
    coverage = set()
    for run in charset.split():
        low, _, high = run.partition("-")
        coverage.update(range(int(low, 16), int(high or low, 16) + 1))
    return coverage


def complete_faces(bitmap):
    """Fill PETSCII screen codes, inverse ISO ranges and reverse spaces."""
    if len(bitmap) != 3 * 256 * 8:
        raise ValueError("expected three 256-glyph Obsidian fonts")

    def copy_glyphs(face, destination, source, count, invert=False):
        start = (face * 256 + source) * 8
        target = (face * 256 + destination) * 8
        glyphs = bitmap[start:start + count * 8]
        if invert:
            glyphs = bytes(value ^ 0xFF for value in glyphs)
        bitmap[target:target + count * 8] = glyphs

    for face in (0, 1):
        copy_glyphs(face, 1, 65, 26)
        copy_glyphs(face, 160, 32, 1, invert=True)
    for destination, source in ((0x00, 0x40), (0x80, 0x60)):
        copy_glyphs(2, destination, source, 32, invert=True)


def main():
    source, output = map(Path, sys.argv[1:])
    coverage = character_coverage(source)
    font = ImageFont.truetype(str(source), 8)
    cache = {}

    def glyph(code):
        if code in (0, 32, 160):
            return bytes(8)
        if code not in cache:
            if code not in coverage:
                bits = geometric(code)
                if bits is None:
                    decomposition = unicodedata.normalize("NFD", chr(code))
                    if len(decomposition) == 2 and decomposition[1] == "\u030c":
                        base = glyph(ord(decomposition[0]))
                        bits = bytes([0x24, 0x18]) + bytes(base[y * 7 // 6] for y in range(6))
                    else:
                        raise ValueError(f"Missing glyph U+{code:04X}")
            else:
                image = Image.new("1", (8, 8))
                ImageDraw.Draw(image).text((0, 0), chr(code), font=font, fill=1)
                bits = bytes(sum(bool(image.getpixel((x, y))) << (7 - x)
                                 for x in range(8)) for y in range(8))
            cache[code] = bits
        return cache[code]

    bitmap = bytearray()
    for face in (petscii(False), petscii(True), iso()):
        for code in face:
            bitmap.extend(glyph(code))
    complete_faces(bitmap)
    output.write_bytes(bitmap)
    print(f"Rasterized three 256-slot faces from {len(cache)} unique printable identities.")


if __name__ == "__main__":
    main()
