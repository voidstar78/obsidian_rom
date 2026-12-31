; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
peek_basic_rom_bank:
    cmp #1
    bne @include_other
@include_self:
    lda #4
    clc
    rts
@include_other:
    sec
    rts
