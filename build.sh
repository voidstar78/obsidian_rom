#!/usr/bin/env bash
set -euxo pipefail
cd -- "$(dirname -- "$0")"

case "${1:-}" in
    ""|--core-only) ;;
    *) echo "usage: bash build.sh [--core-only]" >&2; exit 2 ;;
esac
# Check the BESCII font and license before running the generator, even for --core-only.
for input in third_party/bescii/Bescii-Mono.ttf third_party/bescii/CC0.txt; do
    awk -v path="$input" '$2 == path { print }' third_party/SHA256SUMS | sha256sum -c --quiet -
done
python3 scripts/make-fonts.py third_party/bescii/Bescii-Mono.ttf fonts.bin
echo "76d4e04a99b538e0d8f3b48d09377e41b8aa9d5d7fc914b80dcfe6614da58ce3  fonts.bin" | sha256sum -c -
ca65 --version
ld65 --version
python3 scripts/make-token-bank.py data/token-base.tsv data/observed-r49.tsv data/sanctum-tokens.tsv token-bank.bin
python3 scripts/make-sound-tables.py
python3 scripts/make-resident-tokens.py
python3 scripts/make-native-fonts.py fonts.bin native-fonts.bin
python3 scripts/make-trig-coefficients.py
help_source=${HELP_SOURCE:-data/help.en.json}
python3 scripts/make-help.py "$help_source" asm/help-content.inc
ca65 -I asm --bin-include-dir . -l boot.lst -o boot.o asm/boot.s
ld65 -C asm/cfg/boot.cfg -m boot.map -Ln boot.labels -o boot.linked.bin boot.o
python3 - <<'PY'
from pathlib import Path
linked = Path('boot.linked.bin').read_bytes()
bank_size = 0x4000
assert len(linked) == 10 * bank_size, len(linked)
empty = b"\xff" * bank_size
image = (linked[:bank_size] + empty + linked[bank_size:4 * bank_size]
         + linked[8 * bank_size:9 * bank_size]
         + linked[4 * bank_size:5 * bank_size] + empty
         + linked[5 * bank_size:6 * bank_size] + empty
         + linked[6 * bank_size:7 * bank_size] + linked[9 * bank_size:]
         + linked[7 * bank_size:8 * bank_size])
# Check bank 10's public table independently of source inclusion order.
for entry in (0x06, 0x0c, 0x18, 0x8d, 0x90, 0x09, 0x27, 0x3c, 0x48, 0x4b, 0x54, 0x5d, 0x63, 0x69, 0x6f, 0x72, 0x75, 0x7b, 0x7e, 0x84, 0x87, 0x8a, 0x9f, 0xa2, 0xa5):
    off = 10 * bank_size + entry
    assert image[off] == 0x4c and image[off+2] >= 0xc0, hex(entry)
Path('boot.bin').write_bytes(image)
for bank in (2, 3, 4, 5, 6, 8, 10, 11, 12):
    assert image[(bank + 1) * bank_size - 2:(bank + 1) * bank_size] == b"\x8b\x03"
assert image[4 * bank_size:4 * bank_size + 0x400] == Path("token-bank.bin").read_bytes()[:0x400]

assert image[0x3f80] == 50, "Sanctum R50 version byte"
for address, name in ((0xfea8, "EXTAPI16"), (0xff4a, "CLOSE_ALL"), (0xff4d, "clock_set_date_time"), (0xff50, "clock_get_date_time"), (0xfeb4, "i2c_batch_read"), (0xfeb7, "i2c_batch_write"),
                      (0xfec3, "kbdbuf_put"), (0xfec6, "i2c_read_byte"), (0xfec9, "i2c_write_byte"),
                      (0xfeea, "memory_crc"), (0xff74, "FETCH"), (0xff77, "STASH"), (0xff7d, "PRIMM"), (0xffea, "UDTIM"), (0xff93, "SECOND"), (0xff96, "TKSA"), (0xffa5, "ACPTR"),
                      (0xffa8, "CIOUT"), (0xffab, "UNTLK"), (0xffae, "UNLSN"),
                      (0xffb1, "LISTEN"), (0xffb4, "TALK"), (0xfeed, "memory_decompress"), (0xff5f, "screen_mode"),
                      (0xff62, "screen_set_charset"), (0xff68, "mouse_config"), (0xff6b, "mouse_get"), (0xff6e, "JSRFAR"), (0xff71, "mouse_scan"), (0xff84, "IOINIT"), (0xff81, "CINT"), (0xff8a, "RESTOR"), (0xffe1, "STOP"), (0xffe4, "GETIN"), (0xffe7, "CLALL"), (0xff99, "MEMTOP"), (0xff9c, "MEMBOT"), (0xffba, "SETLFS"),
                      (0xffbd, "SETNAM"), (0xffd2, "CHROUT"), (0xffd5, "LOAD"),
                      (0xffd8, "SAVE"), (0xffed, "SCREEN"), (0xfff0, "PLOT"), (0xfff3, "IOBASE")):
    offset = address - 0xc000
    target = int.from_bytes(image[offset+1:offset+3], "little")
    if name == "ACPTR":
        assert image[target-0xc000] == 0x2c, "ACPTR must start with BIT absolute"
    vectors = {"CHROUT": 0x0326, "LOAD": 0x0330, "SAVE": 0x0332,
               "STOP": 0x0328, "GETIN": 0x032a, "CLALL": 0x032c}
    if name in vectors:
        assert image[offset] == 0x6c and target == vectors[name], (name, target)
        print(f"{name} JMP at ${address:04X} uses vector ${target:04X}")
        continue
    assert image[offset] == 0x4c, name
    assert 0xc000 <= target < 0xffba or (name in ("PLOT", "IOBASE") and 0x6200 <= target < 0x6300) or (name == "CLALL" and 0x9404 <= target < 0x9700), (name, target)
    print(f"{name} JMP at ${address:04X} targets ${target:04X}")
for bank in (0, 4):
    # Bulk framebuffer RAM vectors must reach the same gates from either bank.
    for address in (0xfda7, 0xfdae):
        off = bank * bank_size + address - 0xc000
        gate = image[off:off+7]
        assert gate == image[address-0xc000:address-0xc000+7]
        assert gate[:3] == bytes([0x20, 0x6a, 2]) and gate[5:] == bytes([8, 0x60])
    for entry in (0xfed5, 0xfed8, 0xfedb, 0xfede, 0xfee1, 0xfef0, 0xfeab, 0xffed, 0xff9f, 0xffa2, 0xff4a, 0xff4d, 0xff50):
        off = bank * bank_size + entry - 0xc000
        assert image[off] == 0x4c and image[off+2] >= 0xc0, (bank, entry)
    for entry, vector in ((0xfef6, 0x02e4), (0xfef9, 0x02e6), (0xfefc, 0x02e8), (0xff02, 0x02ec), (0xff08, 0x02f0), (0xff0e, 0x02f4), (0xff11, 0x02f6), (0xff14, 0x02f8), (0xff17, 0x02fa), (0xff1a, 0x02fc), (0xff1d, 0x02fe)):
        off = bank * bank_size + entry - 0xc000
        assert image[off:off+3] == b"\x6c" + vector.to_bytes(2, "little"), (bank, entry)
for offset, name in ((0x3ffa, "NMI"), (0x3ffc, "RESET"), (0x3ffe, "IRQ/BRK")):
    address = int.from_bytes(image[offset:offset + 2], "little")
    assert address == 0x038b if name == "IRQ/BRK" else 0xc000 <= address < 0xfffa, (name, address)
    print(f"{name} vector = ${address:04X}")
PY

if [[ ${1:-} != --core-only ]]; then
    cl65 --version
    python3 scripts/pack.py boot.bin boot-with-tools.bin
fi

# Record the core sources and generators, build-time data, and ROM images.
# The font and third-party input checksums were verified by the build above.
{
    sha256sum -- build.sh asm/cfg/boot.cfg asm/*.s asm/*.inc scripts/*.py data/*.tsv "$help_source" \
        third_party/SHA256SUMS fonts.bin native-fonts.bin token-bank.bin boot.linked.bin boot.bin
    grep '  third_party/bescii/' third_party/SHA256SUMS
    if [[ ${1:-} != --core-only ]]; then
        sha256sum -- boot-with-tools.bin
        grep '  third_party/' third_party/SHA256SUMS | grep -v '  third_party/bescii/'
    fi
} > SHA256SUMS
