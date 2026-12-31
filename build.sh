#!/usr/bin/env bash
set -euxo pipefail
cd -- "$(dirname -- "$0")"

mode=${1:-}
if (( $# > 1 )) || [[ -n "$mode" && "$mode" != --core-only && "$mode" != --verify ]]; then
    echo "usage: bash build.sh [--core-only|--verify]" >&2
    exit 2
fi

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
python3 scripts/make-rom.py boot.linked.bin boot.bin
python3 scripts/verify-rom.py core boot.bin token-bank.bin

if [[ $mode != --core-only ]]; then
    cl65 --version
    python3 scripts/pack.py boot.bin boot-with-tools.bin
fi

# Record the core sources and generators, build-time data, and ROM images.
# The font and third-party input checksums were verified by the build above.
{
    sha256sum -- build.sh asm/cfg/boot.cfg asm/*.s asm/*.inc scripts/*.py data/*.tsv "$help_source" \
        third_party/SHA256SUMS fonts.bin native-fonts.bin token-bank.bin boot.linked.bin boot.bin
    grep '  third_party/bescii/' third_party/SHA256SUMS
    if [[ $mode != --core-only ]]; then
        sha256sum -- boot-with-tools.bin
        grep '  third_party/' third_party/SHA256SUMS | grep -v '  third_party/bescii/'
    fi
} > SHA256SUMS

if [[ $mode == --verify ]]; then
    python3 scripts/verify-rom.py compare boot-with-tools.bin ROM.BIN
fi
