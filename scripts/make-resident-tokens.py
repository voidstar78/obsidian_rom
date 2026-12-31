"""Build indexed spelling tables from the existing SAVE vocabulary."""
from pathlib import Path
from asm_header import ASM_HEADER
import re

words = {}
for line in Path("asm/save-tokens.inc").read_text().splitlines():
    if match := re.fullmatch(r'\s*\.byte (\d+),\$([0-9A-F]+),(0|\$[0-9A-F]+),"(.*)"', line):
        size, prefix, suffix, word = match.groups()
        assert len(word) == int(size), line
        code = (int(prefix, 16), int(suffix.lstrip("$"), 16))
        words.setdefault(code, word)
assert words[0x99, 0] == "PRINT"

rows = ["crunch_literals:"]
for start in range(0x80, 0x100, 8):
    items = (words.get((code, 0), "") for code in range(start, start + 8))
    rows.append("    .byte " + ",".join(str(ord(word)) if len(word) == 1 else "0"
                                       for word in items))
for label, codes in (
    ("crunch_base", [(code, 0) for code in range(0x80, 0x100)]),
    ("crunch_extended", [(0xCE, code) for code in range(0x60, 0xE2)]),
):
    for part in ("lo", "hi"):
        rows.append(f"{label}_{part}:")
        for group in range(0, len(codes), 8):
            refs = [f".{part}byte(crunch_{a:02x}_{b:02x})" if (a, b) in words else "0"
                    for a, b in codes[group:group + 8]]
            rows.append("    .byte " + ",".join(refs))
for (prefix, suffix), word in words.items():
    label = f"crunch_{prefix:02x}_{suffix:02x}"
    prefix_bytes = f'"{word[:-1]}",' if len(word) > 1 else ""
    rows.append(f"{label}: .byte {prefix_bytes}{ord(word[-1]) | 0x80}")
# Operand entry points from the Sanctum statement dispatcher. IF consumes
# its own prefix. PRINT# keeps the text path for command-channel handling.
handlers = {
    "BANK": "basic_bank", "CHAR": "basic_char", "CLS": "basic_cls_done",
    "COLOR": "video_color", "DATA": "basic_data", "DIM": "basic_dim",
    "END": "basic_end", "FLIP": "basic_flip", "FOR": "basic_for",
    "FRAME": "basic_frame", "GOSUB": "basic_gosub", "IF": "basic_if",
    "LINE": "basic_line_draw", "LOCATE": "video_locate",
    "MOVSPR": "basic_movspr", "NEXT": "basic_next_loop", "OVAL": "basic_oval",
    "POKE": "basic_poke", "PRINT": "cmd_print", "PSET": "basic_pset",
    "READ": "basic_read_data", "RECT": "basic_rect", "RESTORE": "basic_restore",
    "RETURN": "basic_return", "SCREEN": "screen_arguments",
    "SLEEP": "basic_sleep", "STOP": "basic_stop", "SYS": "basic_sys",
    "VPOKE": "video_vpoke",
}
rows.extend(("crunch_handler_lo:", "    .byte 0"))
keys = list(handlers)
for part in ("lo", "hi", "len"):
    if part != "lo":
        rows.extend((f"crunch_handler_{part}:", "    .byte 0"))
    for word in keys:
        value = str(0 if word == "IF" else len(word)) if part == "len" else (
            f".{part}byte({handlers[word]})")
        rows.append(f"    .byte {value}")
for label, codes in (
    ("crunch_handler_base", [(token, 0) for token in range(0x80, 0x100)]),
    ("crunch_handler_extended", [(0xCE, token) for token in range(0x80, 0xE2)]),
):
    rows.append(f"{label}:")
    for group in range(0, len(codes), 8):
        refs = [str(keys.index(words[code]) + 1) if words.get(code) in handlers else "0"
                for code in codes[group:group + 8]]
        rows.append("    .byte " + ",".join(refs))
Path("asm/resident-tokens.inc").write_text(ASM_HEADER + "\n".join(rows) + "\n")
