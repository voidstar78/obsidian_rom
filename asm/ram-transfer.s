; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
load_ram_transfer:
@loop:
    lda (prg_source)
    ldx load_operation
    bne @verify
    sta (prg_destination)
    bra @advance
@verify:
    cmp (prg_destination)
    bne @error
@advance:
    jsr load_next_byte
    lda prg_length
    ora prg_length+1
    bne @loop
    jmp load_success
@error:
    lda #$1c
    sec
    rts
