; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Host integration for the independently supplied bank-15 translator.
basload_active = $b4f0
basload_status_cursor = $b4f1
basload_save_requested = $b4f2
basload_pointer = $b3
basload_end = save_scratch+25
basload_result = save_scratch+27
default_disk_device = $0294
basload_call_ram = $02a0
basload_work_start = $0800
basload_cache_start = $6000
basload_vartab = $03e1
basload_message = $bf00

.segment "CODE"
rom_gate prg_write, kernal_save_rom, 2
basload_kernal_save:
    pha
    lda basload_active
    beq @native
    pla
    inc basload_save_requested
    jmp stream_unsupported
@native:
    pla
    jmp prg_write

basload_membot:
    ldx #<basload_work_start
    ldy #>basload_work_start
    rts

.segment "DOS_CORE"
basload_program:
    ; Check the source before releasing the current BASIC program.
    lda fat_cmd_lfn
    jne load_missing
    jsr basload_find_source
    jcs load_missing
    ldx #basload_call_end-basload_call-1
@install:
    lda basload_call,x
    sta basload_call_ram,x
    dex
    bpl @install
    lda #0
    jsr basload_call_ram
    bcc @available
    ldy #0
@message:
    lda basload_unavailable,y
    beq @done
    jsr file_call_console_putc
    iny
    bra @message
@done:
    clc
    rts
@available:
    ldx #7
@save_registers:
    lda $02,x
    pha
    dex
    bpl @save_registers
    ldx #5
@save_pointers:
    lda basload_vartab,x
    pha
    dex
    bpl @save_pointers
    jsr basload_prepare_name

    ; The translator owns banks 1–9 and writes its output in LoRAM.
    ; From this point the previous BASIC program can be replaced.
    stz continue_valid
    stz basload_work_start+1
    stz basload_work_start+2
    stz basload_save_requested
    jsr basload_streams_reset
    inc basload_active
    lda #15
    jsr basload_call_ram
    stz basload_active
    jsr basload_streams_reset
    lda $04
    sta basload_result
    bne @restore_registers_start
    jsr basload_capture
@restore_registers_start:
    jsr file_call_basic_clear_program
    ldx #0
@restore_pointers:
    pla
    sta basload_vartab,x
    inx
    cpx #6
    bcc @restore_pointers
    ldx #0
@restore_registers:
    pla
    sta $02,x
    inx
    cpx #8
    bcc @restore_registers
    lda basload_save_requested
    beq :+
    ldy #0
@save_error:
    lda basload_save_unavailable,y
    beq @newline
    jsr file_call_console_putc
    iny
    bra @save_error
:
    lda basload_result
    beq @import
    bmi @invalid
    lda #'?'
    jsr file_call_console_putc
    ldy #0
@error:
    lda basload_message,y
    beq @newline
    jsr file_call_console_putc
    iny
    bne @error
@newline:
    lda #13
    jsr file_call_console_putc
    clc
    rts
@invalid:
    jmp load_invalid
@import:
    jmp load_replace

basload_prepare_name:
    ; disk_find_file restored the caller's directory and SETNAM arguments.
    ; Pass the full BASIC pathname in bank 0 so OPEN can resolve it again
    ; on both passes, without changing the working directory for #INCLUDE.
    ldy #0
@copy:
    lda (load_name_pointer),y
    sta basload_message,y
    iny
    cpy load_name_length
    bne @copy
    sty $02
    lda #8
    sta $03
    rts

; BASLOAD reports its end pointer four bytes beyond the terminating link.
; Once the utility returns, reuse its session banks for import staging.
basload_capture:
    sec
    lda basload_vartab
    sbc #2
    sta basload_end
    lda basload_vartab+1
    sbc #0
    sta basload_end+1
    cmp #$08
    bcc @invalid
    bne :+
    ldx basload_end
    cpx #3
    bcc @invalid
:
    cmp basic_memtop+1
    bcc @fits
    bne @invalid
    lda basload_end
    cmp basic_memtop
    bcc @fits
    bne @invalid
@fits:
    lda #1
    sta basload_pointer
    lda #8
    sta basload_pointer+1
    stz save_out
    lda #>basload_cache_start
    sta save_out+1
    lda #1
    jsr basload_cache_put
    inc save_out
    lda #8
@store:
    jsr basload_cache_put
    inc save_out
    bne :+
    inc save_out+1
:
    lda basload_pointer
    cmp basload_end
    bne @read
    lda basload_pointer+1
    cmp basload_end+1
    beq @complete
@read:
    lda (basload_pointer)
    inc basload_pointer
    bne @store
    inc basload_pointer+1
    bra @store
@complete:
    lda save_out
    sta load_cache_end
    lda save_out+1
    sta load_cache_end+1
@done:
    rts
@invalid:
    lda #$ff
    sta basload_result
    rts

basload_save_unavailable: .asciiz "?BASLOAD SAVEAS UNAVAILABLE"
basload_unavailable: .byte "?BASLOAD ROM UNAVAILABLE",13,0

; Copy once to fixed RAM. Bank 4 carries a host-authored marker.
; A=15 calls the add-on, all other values check the installation.
basload_call:
    cmp #15
    beq @run
    lda #4
    sta $01
    lda $c000
    eor #'O'
    bne @check
    lda $c001
    eor #'B'
@check:
    cmp #1                  ; Carry clear only when both marker bytes match.
@restore:
    lda #2
    sta $01
    rts
@run:
    sta $01
    jsr $c000
    stz $00
    bra @restore
basload_call_end:
.assert basload_call_ram+basload_call_end-basload_call <= edit_far_ram, error, "BASLOAD trampoline reaches the EDIT bridge"

.segment "DOS_CORE"
rom_gate basload_find_source, disk_find_file, 0
rom_gate basload_streams_reset, basload_streams_reset_rom, 12
rom_gate basload_cache_get, basload_cache_get_rom, 12
rom_gate basload_cache_put, basload_cache_put_rom, 12

.segment "BANNEX"
basload_cache_put_rom:
    pha
    jsr basload_cache_select
    pla
    sta (save_out)
    bra basload_cache_restore

basload_cache_get_rom:
    jsr basload_cache_select
    lda (save_out)
basload_cache_restore:
    pha
    lda load_cache_page
    sta save_out+1
    stz $00
    pla
    rts

basload_cache_select:
    lda save_out+1
    sta load_cache_page
    sec
    sbc #>basload_cache_start
    pha
    and #$1f
    ora #$a0
    sta save_out+1
    pla
    .repeat 5
        lsr
    .endrepeat
    inc a
    sta $00
    rts
