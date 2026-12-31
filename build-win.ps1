# Run from any directory. The packaged ROM.BIN is never overwritten.
param([switch]$Verify)
$ErrorActionPreference = 'Stop'
if ($args.Count) { throw 'Usage: build-win.ps1 [-Verify]' }
if (!(Get-Command python -ErrorAction SilentlyContinue)) {
    throw 'Install Python 3.10-3.12 and add python.exe to PATH.'
}
$options = @()
if ($Verify) { $options += '--verify' }
python "$PSScriptRoot\scripts\build-win.py" @options
exit $LASTEXITCODE
