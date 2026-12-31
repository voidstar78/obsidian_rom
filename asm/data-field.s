; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
data_field_end:
    lda (basic_pointer),y
    beq @done
    cmp #','
    beq @done
    cmp #':'
    beq @done
    iny
    cmp #34
    bne data_field_end
@quoted:
    lda (basic_pointer),y
    beq @done
    iny
    cmp #34
    bne @quoted
    bra data_field_end
@done:
    rts
