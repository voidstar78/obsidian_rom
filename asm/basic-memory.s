; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

; Shared fixed state between the BASIC overlay and screen row links.
fixed_statement_workspace = $b74e
.assert fixed_statement_workspace+$20 <= numeric_state, error, "Statement workspace overlaps numeric state"

basic_memory_pointer = $c0
poke_destination = fixed_statement_workspace+$00

math_peek:
    lda num_fraction
    ora num_fraction+1
    bne memory_bad
    lda num_value
    sta basic_memory_pointer
    lda num_value+1
    sta basic_memory_pointer+1
    jsr bank_read
    sta num_value
    stz num_value+1
    clc
    rts

basic_poke:
    jsr poke_indexed_address
    bcc @address
    jsr video_expression
    bcs memory_bad
@address:
    lda num_fraction
    ora num_fraction+1
    bne memory_bad
    lda num_value
    sta poke_destination
    lda num_value+1
    sta poke_destination+1
    bne @arguments
    ; The current interpreter executes from ROM bank 0. Changing the
    ; ROM selector here would replace its executing instructions.
    lda poke_destination
    cmp #1
    beq memory_bad
@arguments:
    jsr basic_file_comma
    bcs memory_bad
    jsr num_statement_value
    bcs memory_bad
    lda num_value+1
    ; Byte stores truncate fractional values.
    bne memory_bad
    lda poke_destination
    sta basic_memory_pointer
    lda poke_destination+1
    sta basic_memory_pointer+1
    ; Direct writes into the program can change line numbers or links.
    lda poke_destination+1
    cmp #>basic_program_start
    bcc :+
    cmp basic_program_end+1
    bcc @invalidate
    bne :+
    lda poke_destination
    cmp basic_program_end
    bcc @invalidate
    bne :+
@invalidate:
    jsr invalidate_line_index
:
    lda num_value
    jsr bank_write
    clc
    rts

memory_bad:
    sec
    rts

; Public BASIC SYS register mailbox.
sys_a = $030c
sys_x = $030d
sys_y = $030e
sys_p = $030f

.segment "CODE"
basic_sys:
    jsr num_statement_value
    bcs @done
    lda num_fraction
    ora num_fraction+1
    bne @bad
    lda num_value
    sta basic_memory_pointer
    lda num_value+1
    sta basic_memory_pointer+1
    jsr sys_check_index
    jsr native_sys_call
    jmp console_restore_interpreter_font
@bad:
    sec
@done:
    rts

.segment "CODE"

basic_irq_clock_owned = basic_low_workspace+30

native_sys_call:
    ; Give SYS a frame IRQ and retain it when a resident owns CINV.
    php
    sei
    lda $9f26
    pha
    lda #1
    tsb $9f26
    jsr native_sys_dispatch
    pla
    jsr native_sys_restore_ien
    plp
    rts
rom_gate native_sys_restore_ien, native_sys_restore_ien_rom, 12

.segment "BANNEX"
; A holds the pre-SYS interrupt mask. With CINV back at its default,
; undo only the frame enable that BASIC supplied to a resident.
native_sys_restore_ien_rom:
    ldy irq_vector
    cpy #<obsidian_irq_default
    bne @resident
    ldy irq_vector+1
    cpy #>obsidian_irq_default
    bne @resident
    ldy basic_irq_clock_owned
    beq @restore
    stz basic_irq_clock_owned
    and #$fe
    bra @restore
@resident:
    bit #1
    bne @restore
    ldy #1
    sty basic_irq_clock_owned
    ora #1
@restore:
    sta $9f26
    rts

.segment "CODE"
native_sys_dispatch:
    ; A loaded native runtime may zero BSS past the file data.
    lda basic_program_origin+1
    cmp #>basic_program_start
    bne @native
    lda basic_program_origin
    cmp #<basic_program_start
    beq @ordinary
@native:
    jsr native_context_save
    jsr sys_call
    jmp native_context_restore
@ordinary:
    jmp sys_call

.segment "BANNEX"
; Only known bank-zero KERNAL calls with no program writes may
; reuse the search index. Unknown SYS and ordinary RAM copies invalidate.
sys_check_index_rom:
    lda basic_rom_bank
    bne @invalidate
    lda basic_memory_pointer+1
    cmp #$ff
    bne @copy
    lda basic_memory_pointer
    cmp #$38
    beq @done
    bra @invalidate
@copy:
    cmp #$fe
    bne @invalidate
    lda basic_memory_pointer
    cmp #$e7
    bne @invalidate
    lda $05
    cmp #$9f
    beq @done
@invalidate:
    lda #$ff
    sta line_index_count
@done:
    rts
.segment "CODE"
rom_gate sys_check_index, sys_check_index_rom, 12
.segment "BANNEX"
native_stub_snapshot = $ae00
native_stub_length = $aeff
native_context_save_rom:
    ; For a relocated SYS stub, preserve the whole record and zero link.
    sec
    lda basic_program_end
    sbc basic_program_origin
    clc
    adc #2
    bcs @limit
    cmp #16
    bcs @size
    lda #16
    bra @size
@limit:
    lda #255
@size:
    sta native_stub_length
    jsr native_stub_pointer
    ldy #0
@stub:
    lda (basic_pointer),y
    sta native_stub_snapshot,y
    iny
    cpy native_stub_length
    bne @stub
    rts

native_context_restore_rom:
    jsr native_stub_pointer
    ldy #0
@stub:
    lda native_stub_snapshot,y
    sta (basic_pointer),y
    iny
    cpy native_stub_length
    bne @stub
    clc
    rts

native_stub_pointer:
    lda basic_program_origin
    sta basic_pointer
    lda basic_program_origin+1
    sta basic_pointer+1
    rts

.segment "MEMORY_FILL_JUMP"
    jmp kernal_memory_fill

.segment "BANNEX"
; r0 is the address, r1 is the count, A is the byte.
kernal_memory_fill_rom:
    ldx $04
    beq @whole_pages
    inc $05
    bra @setup
@whole_pages:
    ldx $05
    beq @done
@setup:
    ldx $03
    ldy #0
@write:
    sta ($02),y
    cpx #$9f
    beq @decrement
    iny
    bne @decrement
    inc $03
@decrement:
    dec $04
    bne @write
    dec $05
    bne @write
    stx $03
@done:
    rts


.segment "MEMORY_COPY_JUMP"
    jmp kernal_memory_copy

.segment "CODE"
; r0/r1 remain unchanged. r2 decrements to zero. I/O ports are fixed.
copy_source = $c2
copy_target = $c4
kernal_memory_copy:
    cld
    lda $06
    ora $07
    beq @done
    ldx #3
@setup:
    lda $02,x
    sta copy_source,x
    dex
    bpl @setup
    lda copy_source+1
    cmp #$9f
    beq @forward
    lda copy_target+1
    cmp #$9f
    beq @forward
    cmp copy_source+1
    bcc @forward
    bne @ends
    lda copy_target
    cmp copy_source
    bcc @forward
    beq @done
@ends:
    ; Copy descending if the destination starts above the source.
    ldx #2
@add:
    clc
    lda copy_source,x
    adc $06
    sta copy_source,x
    lda copy_source+1,x
    adc $07
    sta copy_source+1,x
    dex
    dex
    bpl @add
@backward:
    lda copy_source
    bne :+
    dec copy_source+1
:
    dec copy_source
    lda copy_target
    bne :+
    dec copy_target+1
:
    dec copy_target
    lda (copy_source)
    sta (copy_target)
    jsr @count
    bne @backward
    rts
@forward:
    lda (copy_source)
    sta (copy_target)
    lda copy_source+1
    cmp #$9f
    beq :+
    inc copy_source
    bne :+
    inc copy_source+1
:
    lda copy_target+1
    cmp #$9f
    beq :+
    inc copy_target
    bne :+
    inc copy_target+1
:
    jsr @count
    bne @forward
@done:
    rts
@count:
    lda $06
    bne :+
    dec $07
:
    dec $06
    lda $06
    ora $07
    rts

.segment "BASIC_CORE"
; Recognize a full four-digit hex address plus a simple numeric scalar.
; Resolving the scalar can allocate it, so verify the comma first.
poke_indexed_address_rom:
    phx
    jsr bank4_basic_spaces
    cmp #'$'
    jne @fallback
    cpx #$f8
    jcs @fallback
    stz poke_destination
    stz poke_destination+1
    ldy #4
@digit:
    inx
    lda basic_line,x
    sec
    sbc #'0'
    cmp #10
    bcc @accumulate
    sbc #'A'-'0'-10
    cmp #10
    jcc @fallback
    cmp #16
    jcs @fallback
@accumulate:
    .repeat 4
        asl poke_destination
        rol poke_destination+1
    .endrepeat
    ora poke_destination
    sta poke_destination
    dey
    bne @digit
    inx
    jsr bank4_basic_spaces
    cmp #','
    bne :+
    ; A complete literal can go directly through the normal POKE checks.
    lda poke_destination
    sta num_value
    lda poke_destination+1
    sta num_value+1
    stz num_fraction
    stz num_fraction+1
    stz num_wide
    pla
    clc
    rts
:
    cmp #'+'
    jne @fallback
    inx
    jsr bank4_basic_spaces
    cmp #'A'
    jcc @fallback
    cmp #'Z'+1
    jcs @fallback
    ; Reject names with legacy system-variable behavior.
    ldy #8
@system_name:
    lda basic_line,x
    cmp poke_system_names,y
    bne @next_name
    lda basic_line+1,x
    cmp poke_system_names+1,y
    beq @fallback
@next_name:
    dey
    dey
    bpl @system_name
    phx
    inx
    lda basic_line,x
    cmp #'0'
    bcc @suffix
    cmp #'9'+1
    bcc @second
    cmp #'A'
    bcc @suffix
    cmp #'Z'+1
    bcs @suffix
@second:
    inx
    lda basic_line,x
@suffix:
    cmp #'%'
    bne :+
    inx
:
    jsr bank4_basic_spaces
    plx
    cmp #','
    bne @fallback
    jsr var_reference_ext_rom
    bcs @fallback
    phx
    jsr var_read_ext_rom
    plx
    bcs @fallback
    lda num_fraction
    ora num_fraction+1
    bne @fallback
    clc
    lda num_value
    adc poke_destination
    sta num_value
    lda num_value+1
    adc poke_destination+1
    sta num_value+1
    pla
    clc
    rts
@fallback:
    plx
    sec
    rts

poke_system_names: .byte "STTIMXMYMB"
.segment "CODE"

.segment "CRC_ENTRY"
    jmp public_memory_crc
.segment "CODE"
rom_gate public_memory_crc, memory_crc_rom, 12
.segment "BANNEX"
; CRC-16/IBM-3740 in ascending byte order, including a partial page.
; Keep the caller's RAM bank, r0 and Y. I/O ports stay fixed.
memory_crc_rom:
    phy
    lda $02
    pha
    lda $03
    pha
    lda #$ff
    sta $06
    sta $07
@next:
    lda $04
    ora $05
    beq @done
    lda ($02)
    eor $07
    sta $07
    ldx #8
@bit:
    asl $06
    rol $07
    bcc :+
    lda $06
    eor #$21
    sta $06
    lda $07
    eor #$10
    sta $07
:
    dex
    bne @bit
    lda $03
    cmp #$9f
    beq @count
    inc $02
    bne @count
    inc $03
@count:
    lda $04
    bne :+
    dec $05
:
    dec $04
    bra @next
@done:
    pla
    sta $03
    pla
    sta $02
    ply
    rts
