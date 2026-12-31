; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
rom_gate select_boot_profile, panel_activate_rom, 6

.segment "BANNEX"
rom_gate load_panel_preferences, panel_load_rom, 6
rom_gate panel_apply_startup, panel_apply_rom, 6

.segment "FONTS"
rom_gate panel_mode_base, geometry_mode_base_rom, 12
rom_gate panel_i2c_write, system_i2c_write_rom, 12

; RTC SRAM layout documented for the X16 KERNAL. Work only in the upper
; half of SRAM. The offsets below are relative to the first profile byte.
panel_rtc = $6f
panel_nv_first = $40
panel_nv_end = $60
panel_nv_length = panel_nv_end-panel_nv_first
panel_nv_checksum = panel_nv_length-1
panel_profile_size = 13
panel_profile_mode = 0
panel_profile_hscale = 2
panel_profile_vscale = 3
panel_profile_hstart = 5
panel_profile_hstop = 6
panel_profile_vstart = 7
panel_profile_vstop = 8
panel_profile_extension = 12
panel_crt_tag = $a1

; Global firmware preferences live in the KERNAL expansion bytes, outside
; both startup profiles and the application's RTC RAM at $20-$3F.
panel_nv_options = $5b-panel_nv_first
panel_nv_option_tag = $5c-panel_nv_first
panel_option_tag = $a6
option_list_alias = $01
option_blue_background = $02
option_known = option_list_alias | option_blue_background
startup_options = native_workspace+$17
.assert edit_argument_length+1 = startup_options, error, "Options overlap EDIT"
.assert startup_options+1 = audio_raw, error, "Options overlap audio"

; Use the statement scratch page only during menu I/O or startup.
; Keep the validated in-memory startup profile for CINT without more I/O.
panel_nv_old = statement_string_buffer
panel_nv_new = panel_nv_old+panel_nv_length
panel_record_mode = panel_nv_new+panel_nv_length
panel_record_flag = panel_record_mode+1
panel_record_geometry = panel_record_flag+1
startup_geometry_flag = cpu816+1
startup_geometry = startup_geometry_flag+1
.assert startup_geometry+6 <= save_publish_size, error, "Startup preferences overlap SAVE"
.assert panel_record_geometry+6 <= statement_string_buffer+$100, error, "NVRAM scratch overflow"

panel_load_rom:
    stz startup_options
    lda #$ff
    sta startup_geometry_flag
    jsr panel_read_nvram
    bcs @done
    jsr panel_check_nvram
    bcs @done
    cmp #0
    bne @done                ; Erased SRAM keeps the Sanctum defaults.
    lda panel_nv_new+panel_nv_option_tag
    cmp #panel_option_tag
    bne :+
    lda panel_nv_new+panel_nv_options
    sta startup_options
:
    jsr panel_extract_profile
    bcs @done
    jmp panel_commit_profile
@done:
    rts

panel_save_options:
    jsr panel_prepare_nvram
    bcs @done
    lda panel_nv_new+panel_nv_option_tag
    cmp #panel_option_tag
    bne @new
    lda panel_nv_new+panel_nv_options
    and #($ff ^ option_known)
    bra @merge
@new:
    lda #0
@merge:
    ora panel_pending_options
    sta panel_nv_new+panel_nv_options
    lda #panel_option_tag
    sta panel_nv_new+panel_nv_option_tag
    jsr panel_checksum
    sta panel_nv_new+panel_nv_checksum
    jsr panel_write_nvram
    bcs @done
    lda panel_nv_new+panel_nv_options
    sta startup_options
@done:
    rts

panel_extract_profile:
    jsr panel_select_profile
    lda panel_nv_new+panel_profile_mode,x
    sta panel_record_mode
    stz panel_record_flag
    lda panel_nv_new+panel_profile_extension,x
    cmp #panel_crt_tag
    bne :+
    inc panel_record_flag
:
    lda panel_nv_new+panel_profile_hscale,x
    sta panel_record_geometry
    lda panel_nv_new+panel_profile_hstart,x
    sta panel_record_geometry+1
    lda panel_nv_new+panel_profile_hstop,x
    sta panel_record_geometry+2
    lda panel_nv_new+panel_profile_vscale,x
    sta panel_record_geometry+3
    lda panel_nv_new+panel_profile_vstart,x
    sta panel_record_geometry+4
    lda panel_nv_new+panel_profile_vstop,x
    sta panel_record_geometry+5
    jmp panel_validate_geometry

panel_commit_profile:
    lda panel_record_mode
    sta startup_screen_mode
    lda panel_record_flag
    sta startup_geometry_flag
    ldx #5
@copy:
    lda panel_record_geometry,x
    sta startup_geometry,x
    dex
    bpl @copy
    clc
    rts

panel_apply_rom:
    lda startup_geometry_flag
    bmi @done
    sta geometry_flag
    ldx #5
@copy:
    lda startup_geometry,x
    sta geometry_live,x
    dex
    bpl @copy
    jmp geometry_write
@done:
    rts

panel_save:
    sta panel_record_mode
    cmp screen_mode
    bne @other_mode
    jsr geometry_read
    bra @copy
@other_mode:
    tax
    jsr panel_mode_base
    jsr geometry_default
@copy:
    lda geometry_flag
    sta panel_record_flag
    ldx #5
:
    lda geometry_live,x
    sta panel_record_geometry,x
    dex
    bpl :-
    jsr panel_validate_geometry
    bcs @done
    jsr panel_prepare_nvram
    bcs @done
    jsr panel_store_profile
    jsr panel_write_nvram
    bcs @done
    jmp panel_commit_profile
@done:
    rts

; A = 0/1 selects a profile. A = $FF toggles the on-RTC active slot.
; Decode/validate first, commit RTC and read back, then change the screen.
panel_activate_rom:
    pha
    jsr panel_prepare_nvram
    pla
    bcs @done
    cmp #$ff
    bne @select
    lda panel_nv_new
    eor #1
@select:
    cmp #2
    bcs @done
    sta panel_nv_new
    jsr panel_extract_profile
    bcs @done
    jsr panel_checksum
    sta panel_nv_new+panel_nv_checksum
    jsr panel_write_nvram
    bcs @done
    jsr panel_commit_profile
    lda startup_screen_mode
    jsr panel_screen
    jsr panel_apply_rom
    clc
@done:
    rts

panel_prepare_nvram:
    jsr panel_read_nvram
    bcs @done
    jsr panel_check_nvram
    bcs @done
    cmp #0
    beq @valid
    ldx #panel_nv_defaults_end-panel_nv_defaults-1
@defaults:
    lda panel_nv_defaults,x
    sta panel_nv_new,x
    dex
    bpl @defaults
@valid:
    clc
@done:
    rts

; On erased RTC RAM, seed the active profile with Sanctum's cold 80x60
; default. Saving a BASIC option must not change the startup resolution.
; Profile 1 gives stock and Sanctum a usable 40x30 second slot.
panel_nv_defaults:
    .byte 0
    .byte 0,$21,128,128,0,0,160,0,240,$61,0,0,0
    .byte 3,$21,64,64,0,0,160,0,240,$61,0,0,0
    .byte 0,0,0,0
panel_nv_defaults_end:
.assert panel_nv_defaults_end-panel_nv_defaults = panel_nv_checksum, error, "Wrong default NVRAM length"

panel_select_profile:
    ldx #1
    lda panel_nv_new               ; Active profile index, validated on read.
    beq :+
    ldx #1+panel_profile_size
:
    rts

panel_store_profile:
    jsr panel_select_profile
    lda panel_record_mode
    sta panel_nv_new+panel_profile_mode,x
    lda panel_record_geometry
    sta panel_nv_new+panel_profile_hscale,x
    lda panel_record_geometry+1
    sta panel_nv_new+panel_profile_hstart,x
    lda panel_record_geometry+2
    sta panel_nv_new+panel_profile_hstop,x
    lda panel_record_geometry+3
    sta panel_nv_new+panel_profile_vscale,x
    lda panel_record_geometry+4
    sta panel_nv_new+panel_profile_vstart,x
    lda panel_record_geometry+5
    sta panel_nv_new+panel_profile_vstop,x
    lda panel_record_flag
    beq :+
    lda #panel_crt_tag
:
    sta panel_nv_new+panel_profile_extension,x
    jsr panel_checksum
    sta panel_nv_new+panel_nv_checksum
    rts

; Stock allows individually cropped start/stop edges. Accept its bounded
; viewport rather than requiring Sanctum's center/scale-derived span.
panel_validate_geometry:
    lda panel_record_mode
    cmp #12
    bcs @invalid
    ldx #0
    jsr @axis
    bcs @invalid
    ldx #3
@axis:
    lda panel_record_geometry,x
    cmp #24
    bcc @invalid
    cmp #193
    bcs @invalid
    lda panel_record_geometry+2,x
    cmp geometry_canvas,x
    bcc :+
    bne @invalid
:
    cmp panel_record_geometry+1,x
    bcc @invalid
    beq @invalid
    clc
    rts
@invalid:
    sec
    rts

panel_read_nvram:
    ldy #panel_nv_first
@read:
    ldx #panel_rtc
    jsr panel_i2c_read
    bcs @done
    sta panel_nv_old-panel_nv_first,y
    sta panel_nv_new-panel_nv_first,y
    iny
    cpy #panel_nv_end
    bne @read
    clc
@done:
    rts

; A=0 for a valid profile, A=1 for uniformly erased SRAM. Reject other
; invalid data without writing it. Only the KERNAL half is checksummed.
panel_check_nvram:
    lda panel_nv_new
    beq @erased
    cmp #$ff
    bne @existing
@erased:
    ldx #panel_nv_length-1
@scan:
    cmp panel_nv_new,x
    bne @existing
    dex
    bpl @scan
    lda #1
    clc
    rts
@existing:
    lda panel_nv_new
    cmp #2
    bcs @invalid
    jsr panel_checksum
    cmp panel_nv_new+panel_nv_checksum
    bne @invalid
    lda #0
    clc
    rts
@invalid:
    sec
    rts

panel_checksum:
    lda #0
    ldx #panel_nv_checksum-1
@sum:
    clc
    adc panel_nv_new,x
    dex
    bpl @sum
    rts

; Commit changed bytes in order, including the checksum last. Verify RTC
; readback before updating the in-memory startup profile. On an I2C
; failure try to restore the original changed bytes, then report failure.
panel_write_nvram:
    ldy #panel_nv_first
@write:
    lda panel_nv_new-panel_nv_first,y
    cmp panel_nv_old-panel_nv_first,y
    beq @next
    ldx #panel_rtc
    jsr panel_i2c_write
    bcs @rollback
@next:
    iny
    cpy #panel_nv_end
    bne @write
    ldy #panel_nv_first
@verify:
    ldx #panel_rtc
    jsr panel_i2c_read
    bcs @rollback
    cmp panel_nv_new-panel_nv_first,y
    bne @rollback
    iny
    cpy #panel_nv_end
    bne @verify
    clc
    rts
@rollback:
    ldy #panel_nv_first
@restore:
    lda panel_nv_old-panel_nv_first,y
    cmp panel_nv_new-panel_nv_first,y
    beq :+
    ldx #panel_rtc
    jsr panel_i2c_write
:
    iny
    cpy #panel_nv_end
    bne @restore
    sec
    rts
