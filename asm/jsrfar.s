; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Public inline far call from the KERNAL ROM bank.
; The call's operands are read before either address window is remapped.
jsrfar_enter_ram = $0384 ; after cursor state, before fixed IRQ entry
jsrfar_leave_ram = $03f8

.segment "JSRFAR_JUMP"
    jmp kernal_jsrfar

.segment "CODE"
kernal_jsrfar:
    php
    sei
    cld
    pha
    phx
    phy
    lda $00
    pha
    lda rom_far_ptr
    pha
    lda rom_far_ptr+1
    pha
    tsx
    ; Stack offsets 1–9 hold pointer high/low, RAM bank, Y/X/A/P,
    ; and the low/high bytes of the original JSR return address.
    lda $0108,x
    sta rom_far_ptr
    lda $0109,x
    sta rom_far_ptr+1
    lda $0106,x
    sta jsrfar_enter_ram+(far_restore_a-far_enter)+1
    lda $0105,x
    sta jsrfar_enter_ram+(far_restore_x-far_enter)+1
    lda #>(jsrfar_leave_ram-1)
    pha
    lda #<(jsrfar_leave_ram-1)
    pha
    ldy #2
    lda (rom_far_ptr),y
    pha
    ; Select the address window. LoRAM callees use the requested RAM bank
    ; for their data while retaining access to the caller's KERNAL ROM.
    cmp #$c0
    lda #0
    rol
    sta jsrfar_enter_ram+(far_bank_select-far_enter)+1
    dey
    lda (rom_far_ptr),y
    pha
    lda $0107,x
    pha
    ldy #3
    lda (rom_far_ptr),y
    pha
    tya
    clc
    adc rom_far_ptr
    sta $0108,x
    bcc :+
    inc $0109,x
:
    lda $0102,x
    sta rom_far_ptr
    lda $0101,x
    sta rom_far_ptr+1
    ldy $0104,x
    plx
    jmp jsrfar_enter_ram

; IRQ stays masked between switching the bank and restoring caller P.
far_enter:
far_bank_select:
    stx $00
far_restore_x:
    ldx #0
far_restore_a:
    lda #0
    rti
far_enter_end:
.assert *-far_enter <= irq_entry-jsrfar_enter_ram, error, "far entry touches IRQ code"

far_leave:
    php
    sei
    cld
    stz $01
    jmp far_finish
far_leave_end:
.assert *-far_leave <= $0400-jsrfar_leave_ram, error, "far return touches framebuffer vectors"

far_finish:
    pha
    phx
    tsx
    lda $0106,x
    sta $00
    ; Move callee results above the saved call state, then drop it.
    lda $0101,x
    sta $0108,x
    lda $0102,x
    sta $0109,x
    lda $0103,x
    sta $010a,x
    txa
    clc
    adc #7
    tax
    txs
    plx
    pla
    plp
    rts

.segment "IOINIT_JUMP"
    jmp kernal_ioinit

.segment "CODE"
; Restore Obsidian's default interrupt sources without clearing application
; channels or changing bank selectors.
kernal_ioinit:
    php
    sei
    stz $9f26
    lda #$0f
    sta $9f27
    lda #$7f
    sta $9f0e
    sta $9f1e
    lda $9f0b
    and #$3f
    ora #$40
    sta $9f0b
    lda #$ff
    sta $9f04
    sta $9f05
    lda #1
    sta $9f26
    plp
    rts
