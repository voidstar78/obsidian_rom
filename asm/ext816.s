; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Native API. R49 reference chapter 5. In bank 0, beside the EXTAPI state.
cpu816 = ext_mirror+1
far816 = cpu816+1
ksp816 = far816+1
depth816 = ksp816+2
user816 = depth816+2
temp816 = user816+2
mode816 = temp816+2
.assert mode816 < save_publish_size, error, "native state overlaps SAVE"
.segment "CODE"
rom_gate init816, detect816, 8
.segment "DOS_FILES"
rom_gate cpu_probe816, system_cpu_rom, 12
detect816:
    ; Clear DOS workspace and command state before mounting the card.
    ldx #0
:
    stz dos_workspace,x
    dex
    bne :-
    ldx #4
:
    stz command_output,x
    dex
    bpl :-
    stz sd_burst_flags
    stz parked_lfn
    ; The CPU and far-bank flags are adjacent for EXTAPI property lookup.
    jsr ext_init
    stz depth816
    stz depth816+1
    stz far816
    jsr cpu_probe816
    sta cpu816
    beq @done
    ; Only execute long addressing on the 816. Restore the byte even
    ; when the machine aliases bank one to conventional low memory.
.setcpu "65816"
.a8
.i8
    lda f:$010400
    pha
    lda $0400
    eor #$ff
    sta f:$010400
    cmp f:$010400
    bne :+
    cmp $0400
    beq :+
    dec far816
:
    pla
    sta f:$010400
@done:
    rts

; Switch directly at a common ROM offset. The legacy bridge uses
; page-one stack offsets and an emulation RTI and cannot enter this API.
.macro native_entry code, slot, tail
.local start
.segment slot
    jmp start
.segment code
start:
    .a16
    pha
    php
    sei
    sep #$20
    .a8
    lda $01
    pha
    lda #8
    sta $01
    .assert *-start = 12, error, "native switch offset"
.segment tail
    plp
    pla
    rts
.endmacro
native_entry "NATIVE_ENTRY","NATIVE_JUMP","NATIVE_EXIT"
native_entry "B4_ENTRY","B4_JUMP","B4_EXIT"
.segment "NATIVE_RETURN"
return816:
    sta $01
.segment "NATIVE_BODY"
    jmp dispatch816
.segment "DOS_FILES"
dispatch816:
    phb
    phk
    plb
    lda $00
    pha
    stz $00
    cld
    ; Stack relative: 1 RAM, 2 DB, 3 ROM, 4 P, 5 selector, 7 return.
    lda 4,s
    and #$ce
    sta 4,s
    rep #$30
    .a16
    .i16
    lda 5,s
    beq @test
    cmp #5
    bcc stack816
    cmp #8
    bcc @io
    bne failed816
    lda far816
    and #$ff
    sta 5,s
    bra done816
@test:
    txa
    phy
    clc
    adc 1,s
    ply
    sta 5,s
    bra done816
@io:
    jmp io816
failed816:
    sep #$20
    .a8
    lda 4,s
    ora #1
    sta 4,s
done816:
    sep #$20
    .a8
    pla
    sta $00
    plb
    pla
    jmp return816

; Stack operations require bank 0. Preserve the JSR continuation while
; moving the frame. Only nested stacks need an on-stack link.
stack816:
    .a16
    lda 3,s
    and #$ff
    bne failed816
    lda 5,s
    cmp #1
    beq @move
    lda depth816
    beq failed816
@move:
    lda 7,s
    sta temp816
    lda 1,s
    tay
    sep #$20
    .a8
    lda 4,s
    sta mode816
    lda 5,s
    rep #$20
    .a16
    and #$ff
    cmp #2
    beq @pop
    cmp #3
    beq @enter
    cmp #4
    beq @leave
    tsc
    clc
    adc #8
    txs
    inc depth816
    ldx depth816
    cpx #1
    bne @link
    sta ksp816
    bra @build
@link:
    pha
    bra @build
@pop:
    dec depth816
    beq @kernel
    tsc
    clc
    adc #8
    tcs
    pla
    tcs
    bra @build
@enter:
    tsc
    clc
    adc #8
    ldx ksp816
    txs
    pha
    bra @build
@kernel:
    lda ksp816
    tcs
    bra @build
@leave:
    tsc
    clc
    adc #8
    tcs
    pla
    tcs
@build:
    lda temp816
    pha
    pha
    sep #$20
    .a8
    lda mode816
    pha
    lda #0
    pha
    phy
    jmp done816
; The ordinary disk code uses the emulation stack and RTI bridge.
; Run it only on page one. Keep the long-pointer accesses native.
rom_gate xread, directory_chrin, 0
rom_gate xwrite, kernal_chrout, 0
rom_gate xopen, directory_open, 0
rom_gate xselect, directory_chkin, 0
rom_gate xclose, directory_close, 0
.macro legacy816 gate
    sec
    xce
    jsr gate
    php
    clc
    xce
    plp
.endmacro

io816:
    .a16
    .i16
    sep #$20
    .a8
    sta mode816
    cmp #7
    bne :+
    cpx #0
    beq :+
    inc mode816              ; 8 = HBLOAD verify
:
    lda 1,s
    sta disk_transfer_bank
    rep #$20
    .a16
    tsc
    sta temp816
    and #$ff00
    cmp #$0100
    beq @run
    lda depth816
    jeq failed816
    lda ksp816
    tcs
@run:
    sep #$30
    .a8
    .i8
    jsr transfer816
    ; A is the error number (zero on success). Restore the exact
    ; native stack even when the caller used an alternate stack.
    tax
    rep #$20
    .a16
    lda temp816
    tcs
    sep #$20
    .a8
    lda disk_transfer_bank
    sta 1,s
    txa
    beq :+
    lda 4,s
    ora #1
    sta 4,s
:
    lda mode816
    cmp #7
    jcc done816
    ; HBLOAD returns narrow A/X/Y. Discard the unused result byte.
    txa
    sta 6,s
    lda 4,s
    ora #$30
    sta 5,s
    pla
    sta $00
    plb
    pla
    plx
    jmp return816

transfer816:
    lda mode816
    cmp #7
    bcs headerless816
    lda $04
    beq :+
    lda far816
    beq @bad
:
    lda mode816
    cmp #6
    beq @writer
    lda dir_selected
    beq @bad
    cmp fat_cmd_lfn
    beq @bad
    bra @go
@writer:
    lda seq_selected
    ora command_output
    ora edit_write_selected
    beq @bad
@go:
    lda $04
    pha
    rep #$20
    .a16
    lda $02
    pha
    lda $06
    pha
    stz $06
    sep #$20
    .a8
    jsr block816
    tax
    rep #$20
    .a16
    pla
    pla
    sta $02
    sep #$20
    .a8
    pla
    sta $04
    txa
    rts
@bad:
    stz $06
    stz $07
    lda #5
    rts

headerless816:
    lda far816
    bne :+
    lda #40
    rts
:
    lda load_secondary
    pha
    lda load_logical_file
    pha
    bne :+
    lda #$fe
    sta load_logical_file
:
    stz load_secondary
    legacy816 xopen
    bcs @restore
    ldx load_logical_file
    legacy816 xselect
    bcs @close
    lda stream_lfn
    beq @read
    lda stream_length
    ora stream_length+1
    ora stream_length+2
    ora stream_length+3
    beq @close
@read:
    jsr block816
@close:
    pha
    lda load_logical_file
    legacy816 xclose
    pla
@restore:
    tax
    pla
    sta load_logical_file
    pla
    sta load_secondary
    txa
    rts

block816:
    lda mode816
    cmp #6
    beq @out
    legacy816 xread
    jcs @error
    ldx dir_status
    cpx #$42
    jeq @error
    ldy mode816
    ldx disk_transfer_bank
    stx $00
    cpy #8
    beq @verify
    sta [$02]
    bra @reset
@verify:
    cmp [$02]
    beq @reset
    stz $00
    lda #$1c
    rts
@out:
    ldx disk_transfer_bank
    stx $00
    lda [$02]
    stz $00
    legacy816 xwrite
    bcs @error
@reset:
    stz $00
    inc $02
    bne @next
    inc $03
    bne @window
    inc $04
    bra @next
@window:
    lda $04
    bne @next
    lda $03
    cmp #$c0
    bne @next
    lda #$a0
    sta $03
    inc disk_transfer_bank
@next:
    lda mode816
    cmp #7
    bcs @status
    rep #$20
    .a16
    inc $06
    lda $06
    cmp 3,s                  ; count below block816's JSR return
    sep #$20
    .a8
    beq @done
@status:
    lda dir_status
    jeq block816
    cmp #$40
    bne @error
@done:
    lda #0
    rts
@error:
    lda #5
    rts
.setcpu "65SC02"

; $FFEE, the native IRQ vector, is also the operand of JMP at SCREEN.
; REP cannot clear M in emulation and is a two-byte NOP on the 65C02.
.segment "CODE"
.setcpu "65816"
.a8
.i8
screen_or_irq816:
    php
    sep #$20
    pha
    rep #$20
    php
    sep #$20
    pla
    and #$20
    beq @native
    pla
    plp
    jmp native_screen
@native:
    pla
    plp
    jmp ($0338)

; Preserve native state and dispatch the ordinary RAM interrupt vector
; using a synthetic emulation frame on the interrupted or saved page one.
native_irq816:
    rep #$30
    .a16
    .i16
    pha
    phd
    lda #0
    tcd
    phb
    phk
    plb
    sep #$20
    .a8
    lda $01
    pha
    stz $01
    lda $00
    pha
    stz $00
    phx
    phy
    rep #$20
    .a16
    tsc
    sta user816
    and #$ff00
    cmp #$0100
    beq :+
    lda ksp816
    tcs
:
    sep #$30
    .a8
    .i8
    sec
    xce
    pea @resume
    php
    jmp obsidian_irq
@resume:
    clc
    xce
    stz $00
    rep #$30
    .a16
    .i16
    lda user816
    tcs
    ply
    plx
    sep #$20
    .a8
    pla
    sta $00
    pla
    jmp irq816_return
.setcpu "65SC02"
