"""Pack the public and Sanctum BASIC token tables for the BASLOAD add-on."""
from pathlib import Path
import sys

baseline, source, extensions, output = map(Path, sys.argv[1:])
tokens = {}
for row in baseline.read_text().splitlines()[1:]:
    code, word = row.split("\t")
    tokens[int(code.replace(",", ""), 16)] = word
for table in (source, extensions):
    for row in table.read_text().splitlines()[1:]:
        code, word = row.split("\t")
        tokens[int(code, 16)] = word

bank = bytearray(b"OBSIDIAN-TOKENS\0")


def append_word(word):
    encoded = word.encode("ascii")
    bank.extend(encoded[:-1])
    bank.append(encoded[-1] | 0x80)


for token in range(0x80, 0xcc):
    append_word(tokens[token])
bank.append(0)
for token in range(0xce80, 0xcec1):
    append_word(tokens[token])
bank.append(0)
# The R49 BASLOAD bridge scans a second extended statement section up
# to the function-table marker. Reserve the public ID gap with names
# outside BASIC's identifier syntax so functions retain their R49 IDs.
for token in range(0xcec1, 0xced0):
    append_word(f"~PAD{token - 0xcec1:02d}")
# Append Sanctum tokens after the public table and legacy function IDs.
for token in range(0xced0, 0xcee2):
    append_word(tokens[token])
bank.append(0)
if len(bank) > 0x400:
    raise SystemExit("BASLOAD keyword table exceeds its ROM allocation")
output.write_bytes(bank.ljust(16384, b"\xff"))
