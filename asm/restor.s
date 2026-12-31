; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Defaults for the documented RAM vectors, using Obsidian's handlers.
.segment "CODE"
rom_gate kernal_restor, kernal_restor_rom, 12

kernal_vector_stop_check:
    jsr keyboard_break_check
    lda #$ff
    bcc :+
    lda #0
:
    rts

.segment "RESTOR_JUMP"
    jmp kernal_restor

.segment "BANNEX"
kernal_restor_rom:
    php
    sei
    ldx #kernal_vector_defaults_end-kernal_vector_defaults-1
@copy:
    lda kernal_vector_defaults,x
    sta irq_vector,x
    dex
    bpl @copy
    plp
    rts

kernal_vector_defaults:
    .word obsidian_irq_default, reset, nmi_handler
    .word dos_open, dos_close, dos_chkin, dos_chkout
    .word dos_clrchn, dos_chrin, native_chrout, kernal_vector_stop
    .word dos_getin, dos_clall, edit_passthrough, dos_load, dos_save
    ; $0338 points to the native IRQ adapter.
    .word nmi_handler, nmi_handler
    .assert *-kernal_vector_defaults = $0338-irq_vector, error, "INIRQ slot"
    .word native_irq816
    .repeat 4
        .word nmi_handler
    .endrepeat
kernal_vector_defaults_end:
.assert irq_vector + kernal_vector_defaults_end-kernal_vector_defaults = $0342, error, "RESTOR vector span changed"

.segment "STOP_JUMP"
    jmp ($0328)

