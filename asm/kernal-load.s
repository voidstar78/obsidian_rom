; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

; SETNAM and SETLFS publish the descriptor used by native file calls.
; load_name_bank identifies the caller's window if the name is banked.
load_name_pointer = $91
load_name_length = $93
load_device = $94
load_secondary = $95
load_operation = $96
load_address = $97
load_logical_file = $99
load_secondary_name = $9a
load_name = fn_busy+1  ; 11 bytes in system RAM bank 0
.assert load_name+11 <= native_workspace, error, "FAT alias overlaps native workspace"
load_name_bank = $0269
disk_transfer_bank = $0262

; LOAD ABI selectors. A selects the operation and SETLFS supplies the
; independent secondary address. Both encodings use the integer 2.
load_raw_secondary = 2
load_vram_first_operation = 2

; Cold-start policy remains separate from the returning KERNAL entry point.
load_prg:
    jsr load_boot_prepare
    bcs @failed
    jmp (prg_entry)
@failed:
    rts
rom_gate load_boot_prepare, load_boot_prepare_rom, 8

.segment "DOS_FILES"
rom_gate boot_setnam, kernal_setnam, 0
rom_gate boot_setlfs, kernal_setlfs, 0
rom_gate boot_load, kernal_load, 0
load_boot_prepare_rom:
    lda #boot_filename_end-boot_filename
    ldx #<boot_filename
    ldy #>boot_filename
    jsr boot_setnam
    lda #1
    ldx #8
    ldy #1
    jsr boot_setlfs
    lda #0
    jsr boot_load
    bcs @failed
    cpx prg_entry
    bne @run
    cpy prg_entry+1
    beq @empty
@run:
    clc
    rts
@empty:
    sec
@failed:
    rts

boot_filename:
    .byte "BOOT.PRG"
boot_filename_end:

.segment "CODE"
kernal_setnam:
    sta load_name_length
    stx load_name_pointer
    sty load_name_pointer+1
    pha
    lda $00
    sta load_name_bank
    pla
    rts

.segment "BANNEX"
load_name_byte_rom:
    tya
    clc
    adc load_name_pointer
    lda load_name_pointer+1
    adc #0
    cmp #$a0
    bcc @fixed
    cmp #$c0
    bcs @fixed
    lda load_name_bank
    beq @fixed
    sta $00
    lda (load_name_pointer),y
    stz $00
    rts
@fixed:
    lda (load_name_pointer),y
    rts

.segment "CODE"
kernal_setlfs:
    sta load_logical_file
    stx load_device
    sty load_secondary
    rts

; Returning LOAD entry. The bank-0 wrapper supplies disk_transfer_bank
; and restore semantics. Device 8 owns the live sector/cache workspace
; for this call, so reject a load while a reader still owns it.
kernal_load:
    pha
    lda stream_lfn
    ora dir_open_file
    ora browse_lfn
    beq @available
    pla
    jmp directory_channel_error
@available:
    pla
    cld
    sta load_operation
    stx load_address
    sty load_address+1
    cmp #4
    jcs load_unsupported
    lda load_secondary
    cmp #3
    jcs load_unsupported
    lda load_device
    cmp #8
    jne @device
    lda load_name_length
    cmp #1
    beq :+
    cmp #3
    bne @regular
    ldy #1
    jsr load_name_byte
    cmp #'='
    bne @regular
    iny
    jsr load_name_byte
    and #$5f
    cmp #'C'
    bne @regular
:
    ldy #0
    jsr load_name_byte
    cmp #'$'
    jeq directory_load
@regular:
    lda fat_enabled
    jne fat32_load
    jsr load_short_name
    jcs @return
    jsr prg_fetch
    jcs @file
    lda load_address
    sta prg_destination
    lda load_address+1
    sta prg_destination+1
    stz prg_source
    lda #>SD_BUFFER
    sta prg_source+1

    lda load_secondary
    cmp #load_raw_secondary
    beq @destination
    lda prg_length+1
    bne @header
    lda prg_length
    cmp #2
    bcc @file
@header:
    ; Secondary 0 skips the two-byte header and keeps caller X/Y.
    ; Secondary 1 also uses the header as the start address.
    lda load_secondary
    beq @skip
    lda SD_BUFFER+$000
    sta prg_destination
    lda SD_BUFFER+$001
    sta prg_destination+1
@skip:
    lda #2
    sta prg_source
    sec
    lda prg_length
    sbc #2
    sta prg_length
    bcs @destination
    dec prg_length+1

@destination:
    lda prg_destination
    sta prg_entry
    lda prg_destination+1
    sta prg_entry+1
    lda prg_length
    ora prg_length+1
    jeq load_success
    lda load_operation
    cmp #load_vram_first_operation
    jcs load_vram_transfer
    lda prg_destination+1
    cmp #>disk_ram_start
    jcc load_unsupported
    cmp #>disk_ram_limit
    bcc @unbanked
    cmp #$a0
    jcc load_unsupported
    cmp #$c0
    jcs load_unsupported
    jmp load_banked_transfer

@unbanked:
    ; The exclusive endpoint may equal the start of reserved disk RAM.
    clc
    lda prg_destination
    adc prg_length
    tax
    lda prg_destination+1
    adc prg_length+1
    cmp #>disk_ram_limit
    bcc @transfer
    jne load_unsupported
    cpx #0
    jne load_unsupported
@transfer:
    jmp load_ram_transfer
@file:
    lda #4
    sec
@return:
    rts
@device:
    lda #5
    sec
    rts

; Convert the supported ASCII 8.3 subset into an eleven-byte FAT name.
rom_gate load_short_name, short_name_rom, 3
.segment "FAT_CORE"
short_name_rom:
    lda load_name_length
    jeq @missing
    cmp #13
    jcs @invalid
    lda #<load_name
    sta prg_match
    lda #>load_name
    sta prg_match+1
    stz load_secondary_name
    ldx #10
    lda #' '
@pad:
    sta load_name,x
    dex
    bpl @pad
    ldx #0
    ldy #0
@next:
    jsr fat_lfn_read_name
    cmp #'.'
    beq @dot
    cmp #$c1
    bcc @ascii
    cmp #$db
    bcs @ascii
    and #$7f
@ascii:
    cmp #'a'
    bcc @upper
    cmp #'z'+1
    bcs @upper
    and #$df
@upper:
    cmp #'A'
    bcc @other
    cmp #'Z'+1
    bcc @store
@other:
    cmp #'~'
    beq @store
    cmp #'$'
    beq @store
    cmp #'_'
    beq @store
    cmp #'-'
    beq @store
    cmp #'0'
    bcc @invalid
    cmp #'9'+1
    bcs @invalid
@store:
    cpx #11
    bcs @invalid
    ; Slot 8 can only be used after a dot explicitly changed the field.
    cpx #8
    bne @write
    pha
    lda load_secondary_name
    beq @invalid_pop
    pla
@write:
    sta load_name,x
    inx
    iny
    cpy load_name_length
    bne @next
    clc
    rts
@dot:
    cpx #0
    beq @invalid
    lda load_secondary_name
    bne @invalid
    inc load_secondary_name
    ldx #8
    iny
    cpy load_name_length
    bcc @next
    bra @invalid
@invalid_pop:
    pla
@invalid:
    lda #4
    sec
    rts
@missing:
    lda #8
    sec
    rts

.segment "CODE"
load_unsupported:
    lda #$1d
    sec
    rts

; Native LOAD returns the exclusive destination address in X/Y.
load_success:
    ldx prg_destination
    ldy prg_destination+1
    clc
    rts

; The fixed-ROM loop can briefly map the destination to copy or compare
; one byte. Return to bank 0 before fetching the next source byte.
load_banked_transfer:
    lda (prg_source)
    ldx disk_transfer_bank
    stx $00
    ldx load_operation
    bne @verify
    sta (prg_destination)
    stz $00
    bra @advance
@verify:
    cmp (prg_destination)
    stz $00
    bne @mismatch
@advance:
    jsr load_next_byte
    lda prg_destination+1
    cmp #$c0
    bne @continue
    inc disk_transfer_bank
    lda #$a0
    sta prg_destination+1
@continue:
    lda prg_length
    ora prg_length+1
    bne load_banked_transfer
    bra load_success
@mismatch:
    lda #$1c
    sec
    rts

load_vram_transfer:
    lda $9f25
    pha
    stz $9f25
    lda prg_destination
    sta $9f20
    lda prg_destination+1
    sta $9f21
    lda load_operation
    and #1
    ora #$10
    sta $9f22
@copy:
    lda (prg_source)
    sta $9f23
    jsr load_next_byte
    lda prg_length
    ora prg_length+1
    bne @copy
    pla
    sta $9f25
    jmp load_success

load_next_byte:
    inc prg_source
    bne @destination
    inc prg_source+1
@destination:
    inc prg_destination
    bne @length
    inc prg_destination+1
@length:
    lda prg_length
    bne @low
    dec prg_length+1
@low:
    dec prg_length
    rts

; LOAD and input streams share this lookup. Resolve the parent temporarily.
; Leave the matched directory entry and file cluster intact on return.
rom_gate disk_find_file, disk_find_file_rom, 3
.segment "FAT_CORE"
disk_find_file_rom:
    lda load_name_length
    pha
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    ldx #3
@save:
    lda fat_cwd,x
    pha
    dex
    bpl @save
    jsr fat_resolve_leaf
    bcs @restore
    stz fat_want_dir
    ; VERIFY and BASIC binary loads share read-only leaf matching.
    lda file_operation
    cmp #basic_binary_read
    beq :+
    cmp #17
    bne @ordinary
:
    ldy load_name_length
    beq @ordinary
@pattern:
    dey
    lda (load_name_pointer),y
    cmp #'*'
    beq @wild
    cmp #'?'
    beq @wild
    cpy #0
    bne @pattern
    bra @ordinary
@wild:
    lda #'C'                 ; dn_lookup returns the source entry only.
    sta dn_op
    lda #1
    sta dm_wild
    jsr dn_lookup
    bra @restore
@ordinary:
    jsr short_name_rom
    bcs @long
    jsr fat_find_rom
    bcc @restore
@long:
    jsr fat_find_long_rom
@restore:
    ; PLA and STA preserve the lookup carry.
    .repeat 4, i
        pla
        sta fat_cwd+i
    .endrepeat
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
    pla
    sta load_name_length
    stz fat_want_dir
    rts
.segment "CODE"
