; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Native programs may keep the BASIC ROM selected for its math API.
; Forward supported KERNAL calls through their bank-0 public entries.
.segment "BASIC_CORE"
rom_gate basic_api_macptr, $ff44, 0
rom_gate basic_api_charset, $ff62, 0
rom_gate basic_api_scan, $ff53, 0
rom_gate basic_api_joy, $ff56, 0
rom_gate basic_api_readst, $ffb7, 0
rom_gate basic_api_setlfs, $ffba, 0
rom_gate basic_api_setnam, $ffbd, 0
rom_gate basic_api_open, $ffc0, 0
rom_gate basic_api_close, $ffc3, 0
rom_gate basic_api_chkin, $ffc6, 0
rom_gate basic_api_chkout, $ffc9, 0
rom_gate basic_api_clrchn, $ffcc, 0
rom_gate basic_api_sprite_position, $fef3, 0
rom_gate basic_api_mouse_scan, $ff71, 0
.segment "BASIC_TAIL_GATES"
    .res 3,$ea
    .assert * = $ff71, lderror, "bank 4 mouse_scan moved"
    jmp basic_api_mouse_scan
    nop
rom_gate basic_api_load, $ffd5, 0
rom_gate basic_api_save, $ffd8, 0
rom_gate basic_api_settim, $ffdb, 0
basic_restor_entry:
    jmp basic_api_restor
    .res 3,$ea
    jmp basic_setmsg
.segment "BASIC_MCIOUT"
rom_gate basic_api_restor, $ff8a, 0
rom_gate basic_setmsg, setmsg_rom, 3
.assert basic_restor_entry = $ff8a, lderror, "BASIC RESTOR entry moved"
rom_gate basic_api_rdtim, $ffde, 0
.segment "BASIC_CORE"
rom_gate basic_api_getin, $ffe4, 0
.segment "BASIC_CORE"
rom_gate basic_api_screen, $ffed, 0
rom_gate basic_api_plot, $fff0, 0
.segment "BASIC_CORE"
rom_gate basic_api_chrin, $ffcf, 0
rom_gate basic_api_chrout, $ffd2, 0
rom_gate basic_api_memory_fill, $fee4, 0
rom_gate basic_api_memory_copy, $fee7, 0
rom_gate basic_api_enter_basic, $ff47, 0
rom_gate basic_api_memtop, $ff99, 0
rom_gate basic_api_membot, $ff9c, 0

.segment "BASIC_MEMORY_JUMPS"
    jmp basic_api_memtop
    jmp basic_api_membot

.segment "BASIC_MEMORY_IO"
    jmp basic_api_memory_fill
    jmp basic_api_memory_copy

.segment "BASIC_SPRITE_POSITION"
    jmp basic_api_sprite_position
.segment "BASIC_MACPTR"
    jmp basic_api_macptr
.segment "BASIC_ENTER_BASIC"
    jmp basic_api_enter_basic
.segment "BASIC_CHARSET"
    jmp basic_api_charset
.segment "BASIC_JOY"
    .assert * = $ff53, lderror, "BASIC joystick_scan address"
    jmp basic_api_scan
    .assert * = $ff56, lderror, "BASIC joystick_get address"
    jmp basic_api_joy
    .assert * = $ff59, lderror, "BASIC file lookup addresses"
    jmp basic_lookup_la
    jmp basic_lookup_sa
.segment "BASIC_CHANNEL_API"
    jmp basic_api_readst
    jmp basic_api_setlfs
    jmp basic_api_setnam
    jmp basic_api_open
    jmp basic_api_close
    jmp basic_api_chkin
    jmp basic_api_chkout
    jmp basic_api_clrchn
    jmp basic_api_chrin
    jmp basic_api_chrout
    jmp basic_api_load
    jmp basic_api_save
    jmp basic_api_settim
    jmp basic_api_rdtim
.segment "BASIC_GETIN"
    jmp basic_api_getin
.segment "BASIC_SCREEN_QUERY"
    jmp basic_api_screen
.segment "BASIC_PLOT"
    jmp basic_api_plot
