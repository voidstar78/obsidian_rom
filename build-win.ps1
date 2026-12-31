# Run from any directory. The packaged ROM.BIN is never overwritten.
# Requires Python 3.12, MSYS2 with make and UCRT64 gcc, and cc65.
# Override tool locations with MSYS2_ROOT and CC65_BIN.
$ErrorActionPreference = 'Stop'
$tag = python -c "import sys; print(sys.implementation.cache_tag)"
if ($LASTEXITCODE -or !$tag) { throw 'Python 3.12 is required on PATH.' }
$deps = Join-Path $env:LOCALAPPDATA "Obsidian-X16\build-deps\$tag-pillow10.2.0-fonttools4.59.0"
# Microsoft Store Python can see redirected AppData paths that PowerShell cannot.
$cached = python -c "import pathlib, sys; p = pathlib.Path(sys.argv[1]); print(int((p/'PIL/Image.py').is_file() and (p/'fontTools/ttLib/__init__.py').is_file()))" $deps
if ($LASTEXITCODE -or $cached -ne '1') {
    python -m pip install --disable-pip-version-check --only-binary=:all: --target $deps Pillow==10.2.0 fonttools==4.59.0
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
python "$PSScriptRoot\scripts\build-win.py" $deps
exit $LASTEXITCODE
