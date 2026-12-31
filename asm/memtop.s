; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "BASIC_CORE"
basic_runtime_init_ext_rom:
    jsr memtop_init
    jmp keyword_init_keyword_rom
rom_gate memtop_init, memtop_init_rom, 12

.segment "BANNEX"
memtop_init_rom:
    ldx #5
:   stz basic_hook_encode,x
    dex
    bpl :-
    stz sys_a
    stz sys_x
    stz sys_y
    stz sys_p
    lda #8
    sta default_disk_device
    jsr console_channels_clear
    stz basic_jiffy_high
    stz basic_irq_clock_owned
    lda #$a7
    sta math_rng
    lda #$23
    sta math_rng+1
    lda #1
    sta basic_ram_bank
    sta basic_bank_register
    ; This block was zeroed by copying the old INPUT overlay.
    ldx #seq_selected-seq_name
@clear_seq:
    stz seq_name,x
    dex
    bpl @clear_seq
    lda #1
    sta console_signal
    stz startup_screen_mode      ; SCREEN 0 (80x60) unless a saved profile overrides it.
    jsr load_panel_preferences
    jsr initialize_base_palette
    jsr console_init_rom
    lda startup_options
    and #option_blue_background
    beq :+
    lda #$61              ; White on blue at cold start.
    sta console_attribute
:
    jsr console_blank_cold_map
    jsr clear_sprite_attributes
    stz system_ym_id
    stz keyboard_i2c_busy
    jsr system_ram_banks_rom
    stx basic_mem_banks
    ldx #<basic_program_top
    ldy #>basic_program_top
    bra memtop_commit

basic_memtop_rom:
    pha
    lda $00
    sta memtop_caller_bank
    stz $00
    pla
    jsr memtop_active_rom
    pha
    lda memtop_caller_bank
    sta $00
    pla
    rts
memtop_caller_bank = $025b

memtop_active_rom:
    pha
    lda basload_active
    beq @basic
    pla
    ldx basic_memtop
    ldy basic_memtop+1
    rts
@basic:
    pla
    bcc @set
    lda basic_mem_banks
    ldx basic_memtop
    ldy basic_memtop+1
    rts
@set:
    cpy #>basic_program_top
    bcc @minimum
    bne memtop_invalid
    cpx #<basic_program_top+1
    bcs memtop_invalid
@minimum:
    cpy arena_bottom+1
    bcc memtop_invalid
    bne @strings
    cpx arena_bottom
    bcc memtop_invalid
@strings:
    ; The documented CLR applies the new ceiling when live strings still
    ; occupy the old arena. Keep their active ceiling until that reset.
    pha
    lda arena_top
    sec
    sbc #1
    pha
    lda arena_top+1
    sbc #0
    cmp basic_end_cap+1
    bne memtop_defer_high
    pla
    cmp basic_end_cap
    bne memtop_defer
    pla
    sta basic_mem_banks
memtop_commit:
    stx basic_memtop
    sty basic_memtop+1
    pha
    jsr memtop_apply
    pla
    clc
    rts
memtop_defer_high:
    pla
memtop_defer:
    pla
    sta basic_mem_banks
    stx basic_memtop
    sty basic_memtop+1
    clc
    rts
memtop_invalid:
    sec
    rts

memtop_apply:
    lda basic_memtop
    sta arena_top
    sec
    sbc #1
    sta basic_end_cap
    lda basic_memtop+1
    sta arena_top+1
    sbc #0
    sta basic_end_cap+1
    clc
    rts

; Public VERA RGB entries 0–15 used by console and text/tile programs.
initialize_base_palette:
    stz $9f25
    stz $9f20
    lda #$fa
    sta $9f21
    lda #$11
    sta $9f22
    ldx #0
@write:
    lda base_palette,x
    sta $9f23
    inx
    cpx #base_palette_end-base_palette
    bne @write
    rts
base_palette:
    .word $000,$fff,$800,$afe,$c4c,$0c5,$00a,$ee7
    .word $d85,$640,$f77,$333,$777,$af6,$08f,$bbb
base_palette_end:

; Reset all 128 eight-byte VERA sprite descriptors. A later program can
; enable sprites safely even when the reset left VRAM powered.
clear_sprite_attributes:
    stz $9f25
    stz $9f20
    lda #$fc
    sta $9f21
    lda #$11
    sta $9f22
    ldx #4
    ldy #0
@byte:
    stz $9f23
    iny
    bne @byte
    dex
    bne @byte
    rts
