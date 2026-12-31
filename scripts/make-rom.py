"""Arrange the linker output in the X16 core ROM bank order."""

import argparse
from pathlib import Path

BANK_SIZE = 0x4000
# Each entry selects a 16 KiB block of boot.linked.bin. Empty banks read as $FF.
BANK_ORDER = (0, None, 1, 2, 3, 8, 4, None, 5, None, 6, 9, 7)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("linked", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    linked = args.linked.read_bytes()
    if len(linked) != 10 * BANK_SIZE:
        parser.error(f"Expected 10 linked banks, got {len(linked)} bytes")
    blocks = [linked[i:i + BANK_SIZE] for i in range(0, len(linked), BANK_SIZE)]
    empty = b"\xff" * BANK_SIZE
    args.output.write_bytes(b"".join(empty if i is None else blocks[i] for i in BANK_ORDER))


if __name__ == "__main__":
    main()
