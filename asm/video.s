; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
statement_vector = $a7
video_parse_offset = basic_low_workspace+19
statement_limit = $b723
video_arg0 = basic_low_workspace+20
video_arg1 = basic_low_workspace+22
video_arg2 = basic_low_workspace+24
video_temp = basic_low_workspace+26
basic_jiffy = $03f5 ; Fixed RAM between the IRQ entry and JSRFAR return.
basic_jiffy_high = basic_jiffy+2
.import __FIXED_ENTRY_RUN__, __FIXED_ENTRY_SIZE__
.assert __FIXED_ENTRY_RUN__ + __FIXED_ENTRY_SIZE__ <= basic_jiffy, lderror, "IRQ entry touches clock"
.assert basic_jiffy_high < jsrfar_leave_ram, error, "clock touches JSRFAR return"

; Check complete registered words without consuming a variable name on failure.
.segment "DOS_CORE"
extended_statement_keyword_rom:
    stx video_parse_offset
    lda basic_line,x
    sec
    sbc #'A'
    cmp #26
    bcs @miss
    tay
    lda statement_group_end,y
    sta statement_limit
    lda statement_group_start,y
    tay
    cpy statement_limit
    beq @miss
@word:
    ldx video_parse_offset
    phy
    lda statement_names,y
    sta var_pointer
    lda statement_names+1,y
    sta var_pointer+1
    ldy #1
    inx
@letter:
    lda (var_pointer),y
    beq @matched
    cmp basic_line,x
    bne @next
    inx
    iny
    bra @letter
@next:
    ply
    iny
    iny
    cpy statement_limit
    bcc @word
@miss:
    ; Still in the file ROM. Return zero on a total miss or +1 and
    ; handler carry if the secondary table consumed the statement.
    ldx video_parse_offset
    jmp extra_statement_rom
@matched:
    ply
    sty sound_match
    lda statement_addresses,y
    sta statement_vector
    lda statement_addresses+1,y
    sta statement_vector+1
    lda #$80
    rts

; Keep both word tables in the same order. Each group is bounded by the
; starting byte offsets for the first letter and the following letter.
statement_names:
statement_a:
    .word name_audiobank
statement_b:
    .word name_basload,name_bank,name_bsave,name_banner
statement_c:
    .word name_cls,name_color,name_clr,name_char,name_cont
statement_d:
    .word name_dim,name_data,name_dos,name_def
statement_e:
    .word name_end,name_edit
statement_f:
    .word name_for
statement_fm:
    .word name_fminit,name_fmnote,name_fmfreq,name_fmvol,name_fmpan,name_fminst,name_fmdrum,name_fmpoke
statement_fmvib:
    .word name_fmvib
statement_fmchord:
    .word name_fmchord
statement_fmplay:
    .word name_fmplay,name_frame,name_flip
statement_g:
    .word name_gosub
statement_h:
    .word name_help
statement_i:
statement_j:
statement_k:
statement_l:
    .word name_locate,name_load,name_line_draw
statement_m:
    .word name_menu,name_mouse,name_movspr
statement_n:
    .word name_next
statement_o:
    .word name_oval
statement_p:
    .word name_poke,name_pset
statement_psg:
    .word name_psginit,name_psgnote,name_psgfreq,name_psgvol,name_psgpan,name_psgwav
statement_psgchord:
    .word name_psgchord
statement_psgplay:
    .word name_psgplay
statement_q:
statement_r:
    .word name_read,name_restore,name_ren,name_return,name_rect,name_ring,name_reset,name_reboot
statement_s:
    .word name_screen,name_save,name_sprmem,name_sprite,name_sleep,name_stop,name_sys
statement_t:
    .word name_tile
statement_u:
statement_v:
    .word name_vpoke
statement_w:
statement_x:
statement_y:
statement_z:
statement_end:
statement_addresses:
    .word basic_chord
    .word basic_basload,basic_bank,basic_bsave,basic_banner
    .word basic_cls_done,video_color,basic_clr,basic_char,basic_cont
    .word basic_dim,basic_data,basic_dos_runtime,basic_def
    .word basic_end,basic_edit
    .word basic_for
    .repeat 9
        .word basic_sound
    .endrepeat
    .word basic_chord,basic_chord,basic_frame,basic_flip
    .word basic_gosub
    .word basic_help
    .word video_locate,basic_load,basic_line_draw
    .word basic_menu,basic_mouse,basic_movspr
    .word basic_next_loop
    .word basic_oval
    .word basic_poke,basic_pset
    .repeat 6
        .word basic_sound
    .endrepeat
    .word basic_chord,basic_chord
    .word basic_read_data,basic_restore,basic_ren,basic_return,basic_rect,basic_ring,basic_restart,basic_restart
    .word screen_arguments,basic_save,basic_sprmem,basic_sprite,basic_sleep,basic_stop,basic_sys
    .word video_tile
    .word video_vpoke
statement_group_start:
    .byte statement_a-statement_names,statement_b-statement_names,statement_c-statement_names,statement_d-statement_names
    .byte statement_e-statement_names,statement_f-statement_names,statement_g-statement_names,statement_h-statement_names
    .byte statement_i-statement_names,statement_j-statement_names,statement_k-statement_names,statement_l-statement_names
    .byte statement_m-statement_names,statement_n-statement_names,statement_o-statement_names,statement_p-statement_names
    .byte statement_q-statement_names,statement_r-statement_names,statement_s-statement_names,statement_t-statement_names
    .byte statement_u-statement_names,statement_v-statement_names,statement_w-statement_names,statement_x-statement_names
    .byte statement_y-statement_names,statement_z-statement_names
statement_group_end:
    .byte statement_b-statement_names,statement_c-statement_names,statement_d-statement_names,statement_e-statement_names
    .byte statement_f-statement_names,statement_g-statement_names,statement_h-statement_names,statement_i-statement_names
    .byte statement_j-statement_names,statement_k-statement_names,statement_l-statement_names,statement_m-statement_names
    .byte statement_n-statement_names,statement_o-statement_names,statement_p-statement_names,statement_q-statement_names
    .byte statement_r-statement_names,statement_s-statement_names,statement_t-statement_names,statement_u-statement_names
    .byte statement_v-statement_names,statement_w-statement_names,statement_x-statement_names,statement_y-statement_names
    .byte statement_z-statement_names,statement_end-statement_names

name_audiobank: .asciiz "AUDIOBANK"
name_flip: .asciiz "FLIP"
name_banner: .asciiz "BANNER"
name_bsave: .byte "B"
name_save: .asciiz "SAVE"
name_dos: .asciiz "DOS"
name_stop: .asciiz "STOP"
name_bank: .asciiz "BANK"
name_char: .asciiz "CHAR"
name_sys: .asciiz "SYS"
name_screen: .asciiz "SCREEN"
name_cls: .asciiz "CLS"
name_def: .asciiz "DEF"
name_dim: .asciiz "DIM"
name_for: .asciiz "FOR"
name_next: .asciiz "NEXT"
name_color: .asciiz "COLOR"
name_locate: .asciiz "LOCATE"
name_tile: .asciiz "TILE"
name_vpoke: .asciiz "VPOKE"
name_data: .asciiz "DATA"
name_read: .asciiz "READ"
name_restore: .asciiz "RESTORE"
name_ren: .asciiz "REN"
name_help: .asciiz "HELP"
name_menu: .asciiz "MENU"
name_load: .asciiz "LOAD"
name_basload: .asciiz "BASLOAD"
name_clr: .asciiz "CLR"
name_cont: .asciiz "CONT"
name_end: .asciiz "END"
name_gosub: .asciiz "GOSUB"
name_return: .asciiz "RETURN"
name_poke: .asciiz "POKE"
name_edit: .asciiz "EDIT"
name_fmplay: .asciiz "FMPLAY"
name_psgplay: .asciiz "PSGPLAY"
name_fmchord: .asciiz "FMCHORD"
name_psgchord: .asciiz "PSGCHORD"
name_fminit: .asciiz "FMINIT"
name_fminst: .asciiz "FMINST"
name_fmnote: .asciiz "FMNOTE"
name_fmfreq: .asciiz "FMFREQ"
name_fmdrum: .asciiz "FMDRUM"
name_fmvol: .asciiz "FMVOL"
name_fmpan: .asciiz "FMPAN"
name_fmpoke: .asciiz "FMPOKE"
name_fmvib: .asciiz "FMVIB"
name_psginit: .asciiz "PSGINIT"
name_psgvol: .asciiz "PSGVOL"
name_psgpan: .asciiz "PSGPAN"
name_psgwav: .asciiz "PSGWAV"
name_psgfreq: .asciiz "PSGFREQ"
name_psgnote: .asciiz "PSGNOTE"
name_mouse: .asciiz "MOUSE"
name_rect: .asciiz "RECT"
name_pset: .asciiz "PSET"
name_movspr: .asciiz "MOVSPR"
name_sprmem: .asciiz "SPRMEM"
name_sprite: .asciiz "SPRITE"
name_line_draw: .asciiz "LINE"
name_frame: .asciiz "FRAME"
name_oval: .asciiz "OVAL"
.segment "DOS_CORE"
name_ring: .asciiz "RING"
name_sleep: .asciiz "SLEEP"
name_reset: .asciiz "RESET"
.segment "BASIC_CORE"
rom_gate basic_restart_ext_rom, basic_restart_rom, 12
.segment "DOS_CORE"
name_reboot: .asciiz "REBOOT"

.segment "CODE"
video_expression:
    stz num_depth
    jmp num_expression

video_byte:
    jsr video_expression
    bcs video_bad
    lda num_value+1
    bne video_bad
    lda num_value
    clc
    rts

video_comma:
    jmp basic_file_comma
video_end:
    jsr basic_spaces
    cmp #1
    rts
video_bad:
    sec
    rts

video_color:
    jsr video_byte
    bcs video_bad
    cmp #16
    bcs video_bad
    sta video_arg0
    jsr basic_spaces
    cmp #0
    bne @background
    lda console_attribute
    and #$f0
    bra @set
@background:
    jsr video_comma
    bcs video_bad
    jsr video_byte
    bcs video_bad
    cmp #16
    bcs video_bad
    asl
    asl
    asl
    asl
    pha
    jsr video_end
    pla
    bcs video_bad
@set:
    ora video_arg0
    sta console_attribute
    clc
    rts

rom_gate video_locate, video_locate_rom, 4

.segment "BASIC_CORE"
rom_gate locate_byte_slow, video_byte, 0

video_locate_rom:
    jsr locate_coordinate
    bcs @invalid
    dec a
    cmp screen_height
    bcs @invalid
    sta video_arg0
    jsr bank4_basic_spaces
    cmp #0
    beq @row
    cmp #','
    bne @invalid
    inx
    jsr locate_coordinate
    bcs @invalid
    dec a
    cmp screen_width
    bcs @invalid
    pha
    jsr bank4_basic_spaces
    cmp #1
    pla
    bcs @invalid
    sta screen_column
@row:
    lda video_arg0
    sta screen_row
    clc
    rts
@invalid:
    sec
    rts

; A complete single-letter scalar with an exact positive byte value can
; be read from its existing packed record. The general parser handles
; undefined, signed, fractional, compound and out-of-range expressions.
locate_coordinate:
    jsr bank4_basic_spaces
    sec
    sbc #'A'
    cmp #26
    bcs @slow
    tay
    phx
    inx
    jsr bank4_basic_spaces
    cmp #0
    beq @scalar
    cmp #','
    bne @restore
@scalar:
    lda scalar_high,y
    beq @restore
    sta var_pointer+1
    lda scalar_low,y
    sta var_pointer
    lda (var_pointer)
    cmp #$81
    bcc @restore
    cmp #$89
    bcs @restore
    ldy #4
@tail:
    lda (var_pointer),y
    bne @restore
    dey
    cpy #1
    bne @tail
    lda (var_pointer),y
    bmi @restore
    ora #$80
    pha
    lda (var_pointer)
    eor #$ff
    clc
    adc #$89
    tay
    pla
    cpy #0
    beq @accepted
@shift:
    lsr a
    bcs @restore
    dey
    bne @shift
@accepted:
    ply
    clc
    rts
@restore:
    plx
@slow:
    jmp locate_byte_slow

.segment "CODE"

video_tile:
    jsr video_byte
    bcs video_bad
    sta video_arg0
    jsr video_comma
    jcs video_bad
    jsr video_byte
    jcs video_bad
    sta video_arg1
    jsr video_comma
    jcs video_bad
    jsr video_byte
    jcs video_bad
    sta video_arg2
    jsr basic_spaces
    cmp #0
    beq @tile_only
    jsr video_comma
    jcs video_bad
    jsr video_byte
    jcs video_bad
    pha
    jsr video_end
    bcs @invalid
    jsr video_write_tile
    pla
    bcs @failed
    sta $9f23
    clc
    rts
@invalid:
    pla
@failed:
    sec
    rts
@tile_only:
    jmp video_write_tile

video_write_tile:
    ldx video_arg0
    ldy video_arg1
    jsr video_layer_tile_address
    bcs @done
    lda video_arg2
    sta $9f23
@done:
    rts

video_vpoke:
    jsr video_byte
    jcs video_bad
    cmp #2
    jcs video_bad
    sta video_arg0
    jsr video_comma
    jcs video_bad
    jsr video_expression
    jcs video_bad
    lda num_value
    sta video_arg1
    lda num_value+1
    sta video_arg1+1
    jsr video_comma
    jcs video_bad
    jsr video_byte
    jcs video_bad
    pha
    jsr video_end
    pla
    jcs video_bad
    stz $9f25
    ldx video_arg1
    stx $9f20
    ldx video_arg1+1
    stx $9f21
    ldx video_arg0
    stx $9f22
    sta $9f23
    clc
    rts

basic_clock_poll:
    pha
    lda $9f26
    and #1
    bne @idle
    lda $9f27
    and #1
    beq @idle
    sta $9f27
    jsr basic_clock_increment
    pla
    sec
    rts
@idle:
    pla
    clc
    rts
basic_clock_increment:
    inc basic_jiffy
    bne @done
    inc basic_jiffy+1
    bne @done
    inc basic_jiffy_high
@done:
    rts

.segment "UDTIM_JUMP"
    jmp basic_clock_increment
.segment "TIME_JUMPS"
    jmp kernal_settim
    jmp kernal_rdtim
.segment "CODE"
kernal_settim:
    php
    sei
    sta basic_jiffy
    stx basic_jiffy+1
    sty basic_jiffy_high
    plp
    rts

kernal_rdtim:
    php
    sei
    jsr basic_clock_poll
    lda basic_jiffy
    ldx basic_jiffy+1
    ldy basic_jiffy_high
    plp
    rts
