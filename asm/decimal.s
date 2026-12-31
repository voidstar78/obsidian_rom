; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"

decimal_pointer = $cd
decimal_end = $b637

num_line_decimal_rom:
    jsr num_line_source_rom
    bra num_decimal_rom
num_line_source_rom:
    lda #<basic_line
    sta decimal_pointer
    lda #>basic_line
    sta decimal_pointer+1
    lda #255
    sta decimal_end
    rts
num_decimal_rom:
    stz num_fraction
    stz num_fraction+1
    stz num_value
    stz num_value+1
    stz num_wide
    jsr num_decimal_byte_rom
    sec
    sbc #'0'
    cmp #10
    bcs @dot_only
@digit:
    sta num_digit
    jsr wide_decimal_digit_rom
@advance:
    inx
    jsr num_decimal_byte_rom
    sec
    sbc #'0'
    cmp #10
    bcc @digit
    jsr num_decimal_byte_rom
    cmp #'.'
    beq num_decimal_fraction
    clc
    rts
@dot_only:
    jsr num_decimal_byte_rom
    cmp #'.'
    beq num_decimal_fraction
@invalid:
    sec
    rts

num_decimal_byte_rom:
    cpx decimal_end
    bcs @end
    phy
    txa
    tay
    lda (decimal_pointer),y
    ply
    rts
@end:
    lda #0
    rts

num_decimal_fraction:
    inx
    stx math_decimal_start
@find:
    jsr num_decimal_byte_rom
    sec
    sbc #'0'
    cmp #10
    bcs @back
    inx
    bra @find
@back:
    phx
    stz num_fraction
    stz num_fraction+1
@next:
    cpx math_decimal_start
    beq @done
    dex
    jsr num_decimal_byte_rom
    sec
    sbc #'0'
    ldy #16
@bit:
    asl num_fraction
    rol num_fraction+1
    rol a
    cmp #10
    bcc @continue
    sbc #10
    inc num_fraction
@continue:
    dey
    bne @bit
    bra @next
@done:
    plx
    clc
    rts



; Set up line literals and evaluate each digit in one ROM-bank visit.
wide_hex_rom:
    jsr num_line_source_rom
    lda #4
    bra num_radix_rom
wide_binary_rom:
    jsr num_line_source_rom
    lda #1

; Accumulate unsigned digits within the positive range of Q24.16.
num_radix_rom:
    sta num_digit
    stz num_value
    stz num_value+1
    stz num_wide
    stz num_fraction
    stz num_fraction+1
    inx
    stz num_started
@digit:
    jsr num_decimal_byte_rom
    cmp #' '
    bne @decode
    ldy num_digit
    cpy #1
    bne @end
    inx
    bra @digit
@decode:
    cmp #'0'
    bcc @end
    cmp #'9'+1
    bcc @decimal_digit
    sec
    sbc #'A'-10
    cmp #10
    bcc @end
    cmp #16
    bcs @end
    bra @check
@decimal_digit:
    sbc #'0'-1  ; Carry is clear after the upper bound comparison.
@check:
    ldy num_digit
    cpy #1
    bne @shift
    cmp #2
    bcs @end
@shift:
    asl num_value
    rol num_value+1
    rol num_wide
    bmi @overflow
    dey
    bne @shift
    ora num_value
    sta num_value
    inc num_started
    inx
    bra @digit
@end:
    lda num_started
    beq @invalid
    clc
    rts
@invalid:
    sec
    rts
@overflow:
    jmp keyword_quantity_keyword_rom

