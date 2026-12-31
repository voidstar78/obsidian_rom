; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
editor_find_span:
    ldx screen_row
    beq @first
    lda editor_links,x
    beq @first
    dex
@first:
    stx editor_first
    lda #1
    sta editor_count
    lda screen_width
    sta editor_limit
    inx
    cpx screen_height
    bcs @done
    lda editor_links,x
    beq @done
    inc editor_count
    asl editor_limit
    lda editor_limit
    cmp #81
    bcc @done
    lda #80
    sta editor_limit
@done:
    rts
