# First positional argument is a writable SD image. Remaining flags go to x16emu.
$ErrorActionPreference = 'Stop'
$emu = $env:X16_EMULATOR
if (!$emu) { $emu = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\x16emu_win64-r49\x16emu.exe')) }
$rom = $env:OBSIDIAN_ROM
if (!$rom) {
    $built = Join-Path $PSScriptRoot 'build/boot-with-tools.bin'
    if (Test-Path -LiteralPath $built -PathType Leaf) { $rom = $built }
}
if (!$rom) { $rom = Join-Path $PSScriptRoot 'ROM.BIN' }
$card = $null
$extra = @($args)
if ($args.Count -and "$($args[0])" -notlike '-*') {
    $card = $args[0]
    $extra = @($args | Select-Object -Skip 1)
}
if (!(Test-Path -LiteralPath $emu -PathType Leaf)) { throw "Set X16_EMULATOR to the path of x16emu.exe. Missing $emu" }
if (!(Test-Path -LiteralPath $rom -PathType Leaf)) { throw "Set OBSIDIAN_ROM to a ROM file. Missing $rom" }
if (!$card) {
    $card = Join-Path $PSScriptRoot 'sd-work.img'
    if (!(Test-Path -LiteralPath $card)) {
        $demo = $env:OBSIDIAN_SD_TEMPLATE
        if (!$demo) { $demo = Join-Path $PSScriptRoot 'sd-card-min.img' }
        if (!(Test-Path -LiteralPath $demo -PathType Leaf)) { throw 'Supply a writable SD image first, set OBSIDIAN_SD_TEMPLATE or place sd-card-min.img beside the launcher.' }
        $temporary = Join-Path $PSScriptRoot ([IO.Path]::GetRandomFileName())
        try {
            [IO.File]::Copy((Resolve-Path -LiteralPath $demo).Path, $temporary, $false)
            [IO.File]::SetAttributes($temporary, [IO.FileAttributes]::Normal)
            [IO.File]::Move($temporary, $card)
        } finally {
            if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary }
        }
    }
}
if (!(Test-Path -LiteralPath $card -PathType Leaf)) { throw "SD card not found: $card" }
if ((Get-Item -LiteralPath $card -Force).IsReadOnly) { throw "SD image is read-only: $card" }
Write-Host "ROM: $rom"
$nvram = Join-Path $PSScriptRoot 'NVRAM.BIN'
& $emu -rtc -joy1 -joy2 -nvram $nvram -ram 2048 -rom $rom -c02 -sdcard $card -nohostfs -noemucmdkeys @extra
exit $LASTEXITCODE
