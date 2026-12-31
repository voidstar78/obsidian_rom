# Obsidian ROM and Sanctum BASIC

## Building the ROM

Run a full build from the repository root.

| Platform | Build | Build and compare with packaged ROM.BIN |
| --- | --- | --- |
| Windows | `build-win.bat` | `build-win.bat -Verify` |
| PowerShell | `.\build-win.ps1` | `.\build-win.ps1 -Verify` |
| Linux | `bash build.sh` | `bash build.sh --verify` |

The comparison exits with a nonzero status if the packaged ROM is missing or
differs from the rebuild. Use `bash build.sh --core-only` for banks 0 through 12.

### Toolchain

Use Python 3.10–3.12 with Pillow 10.2.0 and fontTools 4.59.0, the cc65 tools
(ca65, ld65 and cl65), GNU Make, GCC and Bash. The Windows build was tested
with Python 3.12.10, cc65 V2.19 (4ed31ce), GNU Make 4.4.1 and GCC 15.2.0.

On Windows, install MSYS2 with make and UCRT64 GCC. Set `MSYS2_ROOT` if it
is outside `C:\msys64`. The launcher looks for cc65 in `CC65_BIN`, then on
`PATH`, then in the existing `../../c_code/cc65-snapshot-win32/bin` layout.
Set `CC65_BIN` to the directory containing the executables. The first run
uses pip to cache the two pinned font dependencies under LocalAppData unless
already cached. On Linux install those packages in your Python environment.

### Build outputs

The build regenerates five assembly includes with LF endings. The Windows
wrapper builds in a temporary directory and retains the generated includes in
`build/asm/`. Bash generates them in `asm/`. Git ignores both sets of outputs.

[make-rom.py](scripts/make-rom.py) arranges the linked banks.
[verify-rom.py](scripts/verify-rom.py) checks the core jump tables, vectors,
token data and version before [pack.py](scripts/pack.py) adds X16-Edit in
banks 13 and 14 and BASLOAD in bank 15. The packer checks the third-party
inputs and the assembled add-on digests. No stock ROM or emulator is required.

Windows writes the full image to `build/boot-with-tools.bin`. The Bash build writes `boot-with-tools.bin` in the project root. Both preserve `ROM.BIN`. Include [LICENSE.TXT](LICENSE.TXT) and [THIRD-PARTY-NOTICES.TXT](THIRD-PARTY-NOTICES.TXT) with the ROM.

## Running the R49 emulator

Use run-r49.bat or run-r49.ps1 on Windows and bash run-r49.sh on Linux.
Set X16_EMULATOR to the emulator executable if it is outside the default
location (../../x16emu_win64-r49/x16emu.exe relative to the Windows launcher
or $HOME/x16-dev/emulator/x16emu on Linux).

Pass a writable SD image as the first argument to use it directly. The
emulator can modify that file. Additional arguments go to x16emu.

    .\run-r49.bat "D:\X16\my card.img" -debug
    bash run-r49.sh "$HOME/x16/my card.img" -debug

With no image argument, the launchers reuse sd-work.img beside the scripts.
On first use, set OBSIDIAN_SD_TEMPLATE to an existing SD image or place
sd-card-min.img beside the scripts. The launcher copies the template once
to sd-work.img. No template is bundled. Flags can come first when using
sd-work.img. Both launchers store NVRAM.BIN beside the scripts.

The launcher prints the selected ROM. Selection order is as follows.

1. OBSIDIAN_ROM, if set to a nonempty path. An invalid path stops the launch.
2. The full build output, build/boot-with-tools.bin on Windows or
   boot-with-tools.bin beside the scripts on Linux.
3. The packaged ROM.BIN beside the scripts.

Launching does not rebuild the ROM or check timestamps. Set OBSIDIAN_ROM
to the packaged ROM.BIN to bypass an existing build.

## Upstream inputs

The exact Git commits and URLs are recorded in [SOURCE.TXT](third_party/SOURCE.TXT). File paths in each source directory match the corresponding Git tree and the files are unmodified. The included snapshots are limited to build inputs and license files.

* [X16-Edit a68aa8a](https://github.com/stefan-b-jakobsson/x16-edit/tree/a68aa8aadafc5e69d45b3dc7dfe4b2c9578972de) reports 0.8.3 and reproduces the earlier R49 editor. See the [X16-Edit license](third_party/x16-edit/license).
* [BASLOAD 62135ce](https://github.com/stefan-b-jakobsson/basload-rom/commit/62135ce46d459fd027dabbc5dd51b1efa079d61c) reports 0.2.1 and includes the upstream signature fix after the release tag. See the [BASLOAD license](third_party/basload-rom/LICENSE).
* [LZSA 1.4.1](https://github.com/emmanuel-marty/lzsa/tree/15ee2dfe118eeb8f7683ca44f64821c3a61ca1e5) is a host build tool. See third_party/lzsa/LICENSE, LICENSE.zlib.md, LICENSE.cc0.md and src/libdivsufsort/LICENSE.
* The core derives fonts.bin from the CC0 Bescii-Mono.ttf asset and project glyph generators. See [SOURCE.TXT](third_party/SOURCE.TXT) and [CC0.txt](third_party/bescii/CC0.txt). The Microsoft BASIC license is included in [THIRD-PARTY-NOTICES.TXT](THIRD-PARTY-NOTICES.TXT).

## Checks and updates

The third_party/SHA256SUMS manifest covers only third-party files. Its paths are relative to the project root. Editing third_party/SOURCE.TXT alone requires no checksum update. Both full and core-only builds verify the BESCII font and license before generation, then check fonts.bin against its expected SHA-256 digest. The generated build manifest records scripts/make-fonts.py alongside the other project scripts. Run these commands from the project root. Use the output check for your build platform in Bash or MSYS2.

```bash
sha256sum --quiet -c third_party/SHA256SUMS
# Windows build
sha256sum --quiet -c build/SHA256SUMS
# In-place Bash build
sha256sum --quiet -c SHA256SUMS
```

The output digests in pack.py are reproducibility checks. A mismatch aborts the build. Check compiler versions and changes in compression or assembly before updating any digest. To change a pin, compare the selected upstream revision, review Makefiles and new dependencies, export only required sources and notices, update third_party/SOURCE.TXT and refresh third_party/SHA256SUMS, and verify the resulting bank hashes and emulator tests. Test both direct BASLOAD and Ctrl+F, B from EDIT followed by Ctrl+X, LIST and RUN. Review the add-ons separately from the independent core. Do not add stock System ROM sources or prebuilt banks to the input manifest.
