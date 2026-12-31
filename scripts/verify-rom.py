"""Check the core ROM's jump tables, vectors, token table and version."""

import argparse
from pathlib import Path

BANK_SIZE = 0x4000
ROM_BASE = 0xC000
KERNAL_ENTRIES = (
    (0xFEA8, "EXTAPI16"),
    (0xFEB4, "i2c_batch_read"),
    (0xFEB7, "i2c_batch_write"),
    (0xFEC3, "kbdbuf_put"),
    (0xFEC6, "i2c_read_byte"),
    (0xFEC9, "i2c_write_byte"),
    (0xFEEA, "memory_crc"),
    (0xFEED, "memory_decompress"),
    (0xFF4A, "CLOSE_ALL"),
    (0xFF4D, "clock_set_date_time"),
    (0xFF50, "clock_get_date_time"),
    (0xFF5F, "screen_mode"),
    (0xFF62, "screen_set_charset"),
    (0xFF68, "mouse_config"),
    (0xFF6B, "mouse_get"),
    (0xFF6E, "JSRFAR"),
    (0xFF71, "mouse_scan"),
    (0xFF74, "FETCH"),
    (0xFF77, "STASH"),
    (0xFF7D, "PRIMM"),
    (0xFF81, "CINT"),
    (0xFF84, "IOINIT"),
    (0xFF8A, "RESTOR"),
    (0xFF93, "SECOND"),
    (0xFF96, "TKSA"),
    (0xFF99, "MEMTOP"),
    (0xFF9C, "MEMBOT"),
    (0xFFA5, "ACPTR"),
    (0xFFA8, "CIOUT"),
    (0xFFAB, "UNTLK"),
    (0xFFAE, "UNLSN"),
    (0xFFB1, "LISTEN"),
    (0xFFB4, "TALK"),
    (0xFFBA, "SETLFS"),
    (0xFFBD, "SETNAM"),
    (0xFFD2, "CHROUT"),
    (0xFFD5, "LOAD"),
    (0xFFD8, "SAVE"),
    (0xFFE1, "STOP"),
    (0xFFE4, "GETIN"),
    (0xFFE7, "CLALL"),
    (0xFFEA, "UDTIM"),
    (0xFFED, "SCREEN"),
    (0xFFF0, "PLOT"),
    (0xFFF3, "IOBASE"),
)
INDIRECT = {
    "CHROUT": 0x0326,
    "LOAD": 0x0330,
    "SAVE": 0x0332,
    "STOP": 0x0328,
    "GETIN": 0x032A,
    "CLALL": 0x032C,
}
FRAMEBUFFER_VECTORS = (
    (0xFEF6, 0x02E4),
    (0xFEF9, 0x02E6),
    (0xFEFC, 0x02E8),
    (0xFF02, 0x02EC),
    (0xFF08, 0x02F0),
    (0xFF0E, 0x02F4),
    (0xFF11, 0x02F6),
    (0xFF14, 0x02F8),
    (0xFF17, 0x02FA),
    (0xFF1A, 0x02FC),
    (0xFF1D, 0x02FE),
)
SHARED_JUMPS = (
    0xFED5, 0xFED8, 0xFEDB, 0xFEDE, 0xFEE1, 0xFEF0, 0xFEAB, 0xFFED, 0xFF9F,
    0xFFA2, 0xFF4A, 0xFF4D, 0xFF50,
)
BANK10_JUMPS = (
    0x06, 0x0C, 0x18, 0x8D, 0x90, 0x09, 0x27, 0x3C, 0x48, 0x4B, 0x54, 0x5D, 0x63,
    0x69, 0x6F, 0x72, 0x75, 0x7B, 0x7E, 0x84, 0x87, 0x8A, 0x9F, 0xA2, 0xA5,
)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def word(data, offset):
    return int.from_bytes(data[offset:offset + 2], "little")


def check_kernal(bank):
    for address, name in KERNAL_ENTRIES:
        offset = address - ROM_BASE
        target = word(bank, offset + 1)
        location = f"{name} at {address:#06x}"
        if name in INDIRECT:
            vector = INDIRECT[name]
            require(bank[offset] == 0x6C and target == vector,
                    f"{location} must jump through {vector:#06x}")
            continue
        require(bank[offset] == 0x4C, f"{location} must start with JMP")
        ram_gate = name in ("PLOT", "IOBASE") and 0x6200 <= target < 0x6300
        require(ROM_BASE <= target < 0xFFBA or ram_gate,
                f"{location} has invalid target {target:#06x}")
        if name == "ACPTR":
            require(bank[target - ROM_BASE] == 0x2C, "ACPTR must start with BIT absolute")

    for address, name in ((0xFFFA, "NMI"), (0xFFFC, "RESET"), (0xFFFE, "IRQ/BRK")):
        target = word(bank, address - ROM_BASE)
        valid = target == 0x038B if name == "IRQ/BRK" else ROM_BASE <= target < 0xFFFA
        require(valid, f"Invalid {name} vector {target:#06x}")


def check_jumps(bank, number, offsets):
    for offset in offsets:
        require(bank[offset] == 0x4C and bank[offset + 2] >= 0xC0,
                f"Expected JMP into ROM in bank {number} at {ROM_BASE + offset:#06x}")


def verify(image, tokens):
    require(len(image) == 13 * BANK_SIZE, "Expected 13 core banks")
    banks = [image[i:i + BANK_SIZE] for i in range(0, len(image), BANK_SIZE)]
    check_jumps(banks[10], 10, BANK10_JUMPS)
    for number in (2, 3, 4, 5, 6, 8, 10, 11, 12):
        require(word(banks[number], 0x3FFE) == 0x038B, f"Invalid IRQ vector in bank {number}")
    require(banks[4][:0x400] == tokens[:0x400], "BASIC token table mismatch")
    require(banks[0][0x3F80] == 50, "Expected Sanctum R50 version byte")
    check_kernal(banks[0])

    for number in (0, 4):
        bank = banks[number]
        check_jumps(bank, number, (address - ROM_BASE for address in SHARED_JUMPS))
        for address in (0xFDA7, 0xFDAE):
            offset = address - ROM_BASE
            gate = bank[offset:offset + 7]
            require(gate == banks[0][offset:offset + 7]
                    and gate[:3] == b"\x20\x6a\x02" and gate[5:] == b"\x08\x60",
                    f"Invalid framebuffer gate in bank {number} at {address:#06x}")
        for address, vector in FRAMEBUFFER_VECTORS:
            offset = address - ROM_BASE
            require(bank[offset] == 0x6C and word(bank, offset + 1) == vector,
                    f"Invalid framebuffer vector in bank {number} at {address:#06x}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    core = commands.add_parser("core", help="check the 13-bank core before packing")
    core.add_argument("image", type=Path)
    core.add_argument("tokens", type=Path)
    compare = commands.add_parser("compare", help="compare the complete ROMs byte for byte")
    compare.add_argument("image", type=Path)
    compare.add_argument("reference", type=Path)
    args = parser.parse_args()
    try:
        image = args.image.read_bytes()
        if args.command == "compare":
            require(image == args.reference.read_bytes(),
                    f"{args.image} differs from {args.reference}")
            print(f"Rebuilt image matches {args.reference.name}")
        else:
            verify(image, args.tokens.read_bytes())
            print("Core ROM verification passed")
    except (ValueError, OSError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
