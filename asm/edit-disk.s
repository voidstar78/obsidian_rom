; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
edit_clrchn_gate:
    bit edit_charset
    jvs edit_clrchn
    jmp directory_clrchn

.segment "CODE"
edit_open_gate:
    bit edit_charset
    jvs edit_open
    jmp native_open_channel
.segment "CODE"
edit_close_gate:
    bit edit_charset
    jvs edit_close
    cmp #0
    beq @ordinary
    cmp seq_lfn
    bne @ordinary
    jmp native_seq_close
@ordinary:
    jmp console_close_gate
edit_chkin_gate:
    bit edit_charset
    jvs edit_chkin
    jmp console_chkin_gate
edit_chrin_gate:
    bit edit_charset
    jvs edit_chrin
    jmp console_chrin_gate
.segment "CODE"
edit_cached_status = native_workspace+$d6
edit_input_active = native_workspace+$d7
edit_count = native_workspace+$d9
edit_limit = native_workspace+$da
edit_increment = native_workspace+$db
edit_file_pointer = $c8

rom_gate edit_disk_start, edit_disk_start_rom, 11
edit_disk_finish:
    stz basload_active
    stz edit_write_selected
    rts

.segment "CODE"
edit_open:
    lda load_secondary
    cmp #1
    bne @input
    jsr edit_write_open
    bra edit_disk_return
@input:
    jsr directory_open
    bra edit_disk_return
edit_close:
    cmp #0
    beq @ordinary
    cmp edit_write_lfn
    jeq edit_write_close
@ordinary:
    jsr directory_close
    stz edit_input_active
    lda #0
    clc
    bra edit_disk_return
edit_chkin:
    jsr directory_chkin
    bcs edit_disk_return
    stx edit_input_active
    bra edit_disk_return
edit_clrchn:
    jsr directory_clrchn
    stz edit_input_active
    bra edit_disk_return
edit_getin:
    lda edit_input_active
    bne edit_chrin
    jmp kernal_getin_keyboard
edit_chrin:
    jsr directory_chrin
edit_disk_return:
    pha
    lda dir_status
    sta edit_cached_status
    pla
    rts
dos_bank0_gate ext_ps2_fetch, ext_ps2_fetch_guard, ext_ps2_fetch_call, ext_ps2_fetch_rom, 12, 0
dos_bank0_gate ext_ps2_raw, ext_ps2_raw_guard, ext_ps2_raw_call, ext_ps2_raw_rom, 12, 0

.segment "EXTAPI_JUMP"
    jmp kernal_extapi

.segment "CODE"
kernal_extapi:
    php
    cmp #8
    beq @fetch
    cmp #9
    beq @raw
    plp
    jmp ext_other
@fetch:
    plp
    jmp ext_ps2_fetch
@raw:
    plp
    jmp ext_ps2_raw
rom_gate ext_other, ext_guard, 8

.segment "LIST_UI"
edit_disk_start_rom:
    ; X16EDIT uses the highest RAM bank as a workspace. Relinquish
    ; background playback before handing over to the editor.
    jsr bg_release_rom
    stz edit_write_lfn
    stz edit_cached_status
    stz edit_input_active
    rts
