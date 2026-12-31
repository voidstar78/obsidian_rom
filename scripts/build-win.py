"""Run the shared Bash build in an isolated Windows workspace."""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "build"
CC65_TOOLS = ("ca65.exe", "ld65.exe", "cl65.exe")
GENERATED = {
    "asm/help-content.inc",
    "asm/log-exp-coefficients.inc",
    "asm/resident-tokens.inc",
    "asm/sound-tables.inc",
    "asm/trig-coefficients.inc",
    "fonts.bin",
    "native-fonts.bin",
    "token-bank.bin",
    "boot.linked.bin",
    "boot.bin",
    "boot-with-tools.bin",
}


def find_cc65():
    if os.getenv("CC65_BIN"):
        directory = Path(os.environ["CC65_BIN"]).resolve()
    elif all(shutil.which(tool) for tool in CC65_TOOLS):
        return None
    else:
        # Keep existing X16 workspaces working when cc65 is not on PATH.
        directory = ROOT.parents[1] / "c_code/cc65-snapshot-win32/bin"
    missing = [tool for tool in CC65_TOOLS if not (directory / tool).is_file()]
    if missing:
        raise SystemExit(f"Missing {', '.join(missing)}. Set CC65_BIN or add cc65 to PATH.")
    return directory


def build_environment():
    msys = Path(os.getenv("MSYS2_ROOT") or "C:/msys64").resolve()
    bash = msys / "usr/bin/bash.exe"
    required = [bash, msys / "usr/bin/make.exe", msys / "ucrt64/bin/gcc.exe"]
    for tool in required:
        if not tool.is_file():
            raise SystemExit(f"Missing {tool}. Check MSYS2_ROOT, make and UCRT64 GCC.")
    tools = find_cc65()
    paths = [msys / "usr/bin", msys / "ucrt64/bin"]
    if tools:
        paths.insert(0, tools)
    env = dict(os.environ, PYTHONUTF8="1", CHERE_INVOKING="1")
    env["PATH"] = os.pathsep.join([*map(str, paths), env["PATH"]])
    return bash, env


def python_dependencies():
    # Use Python for the cache check so Store Python sees its redirected AppData.
    tag = sys.implementation.cache_tag
    cache = Path(os.environ["LOCALAPPDATA"]) / "Obsidian-X16/build-deps"
    deps = cache / f"{tag}-pillow10.2.0-fonttools4.59.0"
    if not all((deps / f).is_file() for f in ("PIL/Image.py", "fontTools/ttLib/__init__.py")):
        subprocess.run([
            sys.executable, "-m", "pip", "install", "--disable-pip-version-check",
            "--only-binary=:all:", "--target", str(deps),
            "Pillow==10.2.0", "fonttools==4.59.0",
        ], check=True)
    return deps


def stage_sources(work):
    shutil.copy2(ROOT / "build.sh", work)
    ignore = shutil.ignore_patterns("*.bin", "*.BIN", "__pycache__")
    for name in ("data", "scripts", "third_party"):
        shutil.copytree(ROOT / name, work / name, ignore=ignore)
    # Never let old generated includes hide a missing generation step.
    for path in (ROOT / "asm").rglob("*"):
        relative = path.relative_to(ROOT)
        if not path.is_file() or path.suffix.lower() == ".bin" or relative.as_posix() in GENERATED:
            continue
        (work / relative).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, work / relative)


def publish(work):
    # Keep referenced intermediates and make the manifest usable from ROOT.
    lines = []
    for line in (work / "SHA256SUMS").read_text().splitlines():
        digest, name = line[:64], line[66:]
        if name in GENERATED:
            name = "build/" + name
        lines.append(f"{digest}  {name}\n")
    for name in sorted(GENERATED | {"boot.map", "boot.labels", "boot.lst"}):
        destination = OUTPUT / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(work / name, destination)
    (OUTPUT / "SHA256SUMS").write_bytes("".join(lines).encode("utf-8"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify", action="store_true", help="fail if the build differs from ROM.BIN")
    args = parser.parse_args()
    if not (3, 10) <= sys.version_info[:2] <= (3, 12):
        parser.error("Use Python 3.10-3.12 for the pinned Windows font dependencies.")
    bash, env = build_environment()
    env["PYTHONPATH"] = str(python_dependencies())
    env["OBSIDIAN_PYTHON"] = Path(sys.executable).as_posix()
    with tempfile.TemporaryDirectory(prefix="obs-build-") as directory:
        work = Path(directory)
        stage_sources(work)
        # Use the same Windows interpreter that installed the font dependencies.
        command = 'python3() { "$OBSIDIAN_PYTHON" "$@"; }; export -f python3; bash build.sh'
        subprocess.run([bash, "-c", command], cwd=work, env=env, check=True)
        publish(work)

    rebuilt = (OUTPUT / "boot-with-tools.bin").read_bytes()
    print("Rebuilt SHA256", hashlib.sha256(rebuilt).hexdigest())
    packaged = ROOT / "ROM.BIN"
    if args.verify:
        subprocess.run([
            sys.executable, ROOT / "scripts/verify-rom.py", "compare",
            OUTPUT / "boot-with-tools.bin", packaged,
        ], check=True)
    elif packaged.is_file():
        print("Matches supplied ROM.BIN:", rebuilt == packaged.read_bytes())


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode)
