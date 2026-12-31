"""Derive two PETSCII screen-code fonts from Obsidian's own glyphs."""
from pathlib import Path
import sys

raw = Path(sys.argv[1]).read_bytes()
assert len(raw) == 3 * 2048
output = bytearray()
for face in range(2):
    font = raw[face * 2048:(face + 1) * 2048]
    normal = b"".join(font[first * 8:last * 8] for first, last in (
        (0x40, 0x60), (0x20, 0x40), (0x60, 0x80), (0xa0, 0xc0)
    ))
    output.extend(normal)
    output.extend(byte ^ 255 for byte in normal)
Path(sys.argv[2]).write_bytes(output)
