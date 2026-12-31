; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
save_copy_ram = $0361
copy_rom_span_ram = save_copy_ram
save_src = $af
save_out = $b1

file_operation = $0261

basic_save:
    lda #0
    bra file_overlay
basic_load:
    lda #1
    bra file_overlay
basic_basload:
    lda #2
    bra file_overlay
basic_menu:
    lda #3
    bra file_overlay
basic_help:
    lda #4
    bra file_overlay
basic_ren:
    lda #5
    bra file_overlay
directory_console:
    lda #6
    bra file_overlay
basic_list:
    lda #7
file_overlay:
    pha
    jsr invalidate_line_index
    pla
    cmp #3
    bcs @dispatch
    bit seq_open_flag
    bvs @busy
@dispatch:
    sta file_operation
    lda $00
    pha
    stz $00
    jsr files_dispatch_gate
    pla
    sta $00
    rts

@busy:
    sec
    rts

install_bank_copier:
    ldx #save_copy_end-copy_rom_span-1
@install:
    lda copy_rom_span,x
    sta save_copy_ram,x
    dex
    bpl @install
    rts

; A is the ROM bank, Y is the last byte offset, up to 254.
copy_rom_span:
    sta $01
@byte:
    lda (save_src),y
    sta (save_out),y
    dey
    cpy #$ff
    bne @byte
    stz $01
    rts
save_copy_end:
.assert save_copy_ram+save_copy_end-copy_rom_span <= keyboard_i2c_busy, error, "Bank copier crosses I2C state"

; LOAD presents a single virtual $A000-$F8FF cache over RAM banks 1-3.
; These routines run in fixed ROM while the overlay's RAM bank is hidden.
load_cache_page = $bf

load_cache_put:
    pha
    jsr load_cache_select
    pla
    sta (save_out)
    bra load_cache_restore

load_cache_get:
    jsr load_cache_select
    lda (save_out)
load_cache_restore:
    pha
    lda load_cache_page
    sta save_out+1
    stz $00
    pla
    rts

; Preserve X and Y and map the selected virtual page to $A0-$BF.
load_cache_select:
    lda save_out+1
    sta load_cache_page
    and #$1f
    ora #$a0
    sta save_out+1
    lda load_cache_page
    cmp #$c0
    bcc @first
    cmp #$e0
    bcc @second
    lda #3
    bra @select
@second:
    lda #2
    bra @select
@first:
    lda #1
@select:
    sta $00
    rts
