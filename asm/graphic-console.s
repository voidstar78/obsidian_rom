; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; KERNAL graphics services shared by the system and BASIC jump tables.
.macro gcon_table paging, image, init, put, get, sprite, vectors, sprvec, body
.segment vectors
    jmp paging
    jmp image
    jmp init
    jmp put
    jmp get
.segment sprvec
    jmp sprite
.segment body
    rom_gate paging, gcon_paging, 8
    rom_gate image, gcon_image, 8
    rom_gate init, gcon_init, 8
    rom_gate put, gcon_put, 8
    rom_gate get, gcon_get, 8
    rom_gate sprite, gcon_sprite, 8
.endmacro
gcon_table kpmsg,kimage,kinit,kput,kget,ksprite,"GC_JUMPS","SPRITE_IMAGE","CODE"
gcon_table bpmsg,bimage,binit,bput,bget,bsprite,"BASIC_GC_JUMPS","BASIC_SPRITE_IMAGE","BASIC_CORE"

.segment "DOS_FILES"
; Reuse SPRMEM scratch while the native sprite API owns the hardware.
si_number = sprite_index
si_width = sprite_xy
si_rows = sprite_xy+1
si_page = sprite_xy+2
si_flags = sprite_xy+3
si_mask = sprite_fields
si_bits = sprite_fields+1
si_pixels = sprite_fields+2
si_bank = sprite_fields+3
si_mbank = sprite_fields+4

; VERA page per sprite. 0..5 have 4K each. Keep 6 and 7 at their
; conventional addresses and fit 24 more small images around them.
si_pages:
    .byte $30,$40,$50,$60,$70,$80,$90,$a0
    .repeat 12,I
        .byte $91+I
    .endrepeat
    .repeat 12,I
        .byte $a1+I
    .endrepeat
si_size:
    ldx #0
:   cmp si_dims,x
    beq @ok
    inx
    cpx #4
    bcc :-
    rts
@ok:
    txa
    clc
    rts
si_dims: .byte 8,16,32,64

gcon_sprite:
    php
    pha
    lda $00
    pha
    stz $00
    sta si_bank
    sta si_mbank
    stx si_width
    sty si_rows
    lda #0
    rol
    sta si_mask
    pla
    tax
    pla
    phx
    cld
    cmp #32
    jcs @bad
    ldx $03
    cpx #$c0
    jcs @bad
    ldx si_mask
    beq :+
    ldx $05
    cpx #$c0
    jcs @bad
:
    sta si_number
    tax
    lda si_pages,x
    sta si_page
    lda si_width
    jsr si_size
    jcs @bad
    sta si_flags
    lda si_rows
    jsr si_size
    jcs @bad
    ldy si_number
    cpy #6
    bcc :+
    clc
    adc si_flags
    cmp #3              ; at most 256 pixels per small slot
    jcs @bad
    sec
    sbc si_flags
:   asl
    asl
    ora si_flags
    asl
    asl
    asl
    asl
    sta si_flags
    lda $06
    cmp #1
    beq @start
    ldx si_mask
    jne @bad
    cmp #4
    beq @start
    cmp #8
    jne @bad
@start:
    ldx #3
:   lda $02,x
    pha
    dex
    bpl :-
    stz $9f25
    stz $9f20
    lda si_page
    sta $9f21
    lda #$11
    sta $9f22
@row:
    ldy si_width
@byte:
    ldx #0
    jsr si_read
    ldx $06
    cpx #1
    beq @expand
    sta $9f23
    cpx #4
    bne :+
    dey
:   dey
    bne @byte
    bra @endrow
@expand:
    sta si_pixels
    lda #$ff
    ldx si_mask
    beq :+
    ldx #2
    jsr si_read
:   sta si_bits
    ldx #8
@pixel:
    asl si_pixels
    lda #1
    bcs :+
    lda #16
:   asl si_bits
    bcs :+
    lda #0
:   sta $9f23
    dey
    dex
    bne @pixel
    cpy #0
    bne @byte
@endrow:
    dec si_rows
    bne @row
    ldx #0
:   pla
    sta $02,x
    inx
    cpx #4
    bne :-
    lda si_number
    asl
    asl
    asl
    sta $9f20
    lda #$fc
    sta $9f21
    lda #1
    sta $9f22
    lda si_page
    asl
    asl
    asl
    sta $9f23
    inc $9f20
    lda si_page
    lsr
    lsr
    lsr
    lsr
    lsr
    ora #8
    ldx $06
    cpx #4
    beq :+
    ora #$80
:   sta $9f23
    lda $9f20
    ora #7
    sta $9f20
    lda si_flags
    sta $9f23
    plx
    stx $00
    plp
    ldx #0
    ldy #32
    clc
    rts
@bad:
    pla
    sta $00
    plp
    sec
    rts

; Independent r0/r1 streams, including a crossing at the RAM bank edge.
si_read:
    lda si_bank
    cpx #0
    beq :+
    lda si_mbank
:   sta $00
    lda ($02,x)
    stz $00
    inc $02,x
    bne @out
    inc $03,x
    pha
    lda $03,x
    cmp #$c0
    bne @restore
    lda #$a0
    sta $03,x
    cpx #0
    bne :+
    inc si_bank
    bra @restore
:   inc si_mbank
@restore:
    pla
@out:
    rts

; Graphics console lifetime starts at console_init. System bank 0, in
; SAVE staging after the last DEF FN frame. No BASIC arena allocation.
gcon_state = $b344
.assert fn_frame_pointer_save+2 <= gcon_state, error, "console overlaps FN"
gcon_x = gcon_state
gcon_y = gcon_state+2
gcon_height = gcon_state+3
gcon_msg = gcon_state+4
gcon_msgbank = gcon_state+6
gcon_count = gcon_state+7
gcon_next = gcon_state+8
gcon_length = gcon_state+9
gcon_width = gcon_state+10
gcon_delta = gcon_state+12
gcon_tall = gcon_state+13
gcon_base = gcon_state+14
gcon_input = gcon_state+15
gcon_index = gcon_state+16
gcon_span = gcon_state+17
gcon_pic = gcon_state+19
gcon_bank = gcon_state+25
gcon_word = gcon_state+26
gcon_line = gcon_word+64
gcon_adv = gcon_line+49
.assert gcon_adv+49 <= dos_workspace, error, "console exceeds system page"

rom_gate gcon_metrics, graph_get_char_size_rom, 12
rom_gate gcon_draw, graph_put_char_rom, 12
rom_gate gcon_keyboard, kernal_getin_keyboard, 0

.macro gcon_enter
    php
    pha
    lda $00
    stz $00
    sta gcon_bank
    ldx #11
:   lda $02,x
    pha
    dex
    bpl :-
    tsx
    lda $010e,x
    lsr
    lda $010d,x
    cld
.endmacro
gcon_leave:
    tay
    ldx #0
:   pla
    sta $02,x
    inx
    cpx #12
    bne :-
    lda gcon_bank
    sta $00
    pla
    plp
    tya
    rts

gcon_init:
    gcon_enter
    jsr graph_set_window_rom
    lda graph_window_active
    bne @bounds
    ldx #3
:   stz graph_window_origin,x
    lda graph_limits,x
    sta graph_window_end,x
    dex
    bpl :-
    inc graph_window_active
@bounds:
    ldx #24
    stz gcon_length_in
:   stz gcon_state,x
    dex
    bpl :-
    sec
    lda graph_window_end
    sbc graph_window_origin
    sta gcon_span
    lda graph_window_end+1
    sbc graph_window_origin+1
    sta gcon_span+1
    lda graph_window_origin+2
    sta gcon_y
    jsr gcon_home
    stz graph_char_style
    stz graph_stroke
    lda #1
    sta graph_fill
    sta graph_background
    jsr graph_clear_window_rom
    jmp gcon_leave

gcon_paging:
    gcon_enter
    lda $02
    sta gcon_msg
    lda $03
    sta gcon_msg+1
    lda gcon_bank
    sta gcon_msgbank
    stz gcon_count
    jmp gcon_leave

gcon_home:
    lda graph_window_origin
    sta gcon_x
    lda graph_window_origin+1
    sta gcon_x+1
    lda #10
    sta gcon_height
    rts

; Compare prospective advance with space to the right. C=1 fits.
gcon_fits:
    sec
    lda graph_window_end
    sbc gcon_x
    tay
    lda graph_window_end+1
    sbc gcon_x+1
    bcc @done
    cmp gcon_width+1
    bne @done
    cpy gcon_width
@done:
    rts
gcon_wrap:
    jsr gcon_fits
    bcs @done
    lda gcon_x
    cmp graph_window_origin
    bne gcon_break
    lda gcon_x+1
    cmp graph_window_origin+1
    bne gcon_break
@done:
    rts

gcon_break:
    lda gcon_height
    clc
    adc gcon_count
    bcc :+
    lda #255
:   sta gcon_count
    lda gcon_y
    clc
    adc gcon_height
    bcs @cap
    cmp graph_window_end+2
    bcc :+
@cap:
    lda graph_window_end+2
:   sta gcon_y
    jsr gcon_home
    lda #10
    jsr gcon_room
    lda gcon_msg
    ora gcon_msg+1
    beq @done
    lda graph_window_end+2
    sec
    sbc graph_window_origin+2
    sec
    sbc gcon_count
    jcc gcon_pause
    cmp #20
    jcc gcon_pause
@done:
    rts

; Scroll exactly the pixels needed. Keep both copy and fill in the window.
gcon_room:
    cmp gcon_height
    bcc :+
    sta gcon_height
:   lda graph_window_end+2
    sec
    sbc gcon_y
    cmp gcon_height
    bcs @done
    eor #$ff
    sec
    adc gcon_height
    sta gcon_delta
    lda gcon_y
    sec
    sbc graph_window_origin+2
    cmp gcon_delta
    bcs :+
    sta gcon_delta
:   lda gcon_delta
    beq @done
    ldx #3
:   lda graph_window_origin,x
    sta $02,x
    sta $06,x
    dex
    bpl :-
    clc
    lda $04
    adc gcon_delta
    sta $04
    lda gcon_span
    sta $0a
    lda gcon_span+1
    sta $0b
    sec
    lda graph_window_end+2
    sbc $04
    sta $0c
    stz $0d
    beq :+
    jsr graph_move_rect_rom
:   sec
    lda gcon_y
    sbc gcon_delta
    sta gcon_y
    sec
    lda graph_window_end+2
    sbc gcon_delta
    jmp gcon_erase_bottom
@done:
    rts
gcon_erase_bottom:
    ldx graph_window_origin+2
    phx
    sta graph_window_origin+2
    jsr graph_clear_window_rom
    pla
    sta graph_window_origin+2
@done:
    rts

gcon_pause:
    lda graph_stroke
    pha
    lda graph_fill
    pha
    lda graph_char_style
    pha
    stz gcon_index
@loop:
    lda gcon_msg
    sta $02
    lda gcon_msg+1
    sta $03
    ldy gcon_index
    lda gcon_msgbank
    sta $00
    lda ($02),y
    stz $00
    beq @wait
    cmp #13
    beq @wait
    cmp #10
    beq @wait
    jsr gcon_measure
    jsr gcon_fits
    bcc @wait
    lda gcon_input
    jsr gcon_paint
    inc gcon_index
    bne @loop
@wait:
    jsr gcon_key
    pla
    sta graph_char_style
    pla
    sta graph_fill
    pla
    sta graph_stroke
    stz gcon_count
    jsr gcon_home
    lda gcon_y
    jmp gcon_erase_bottom

gcon_put:
    gcon_enter
    bcc @immediate
    cmp #32
    beq @immediate
    cmp #13
    beq @immediate
    cmp #10
    beq @immediate
    ldx gcon_length
    sta gcon_word,x
    inc gcon_length
    cpx #63
    bne @leave
    jsr gcon_flush
    bra @leave
@immediate:
    pha
    jsr gcon_flush
    pla
    jsr gcon_emit
@leave:
    jmp gcon_leave

gcon_flush:
    lda gcon_length
    beq @done
    stz gcon_width
    stz gcon_width+1
    ldy #0
@size:
    lda gcon_word,y
    phy
    jsr gcon_metrics
    ply
    bcs :+
    txa
    clc
    adc gcon_width
    sta gcon_width
    bcc :+
    inc gcon_width+1
:   iny
    cpy gcon_length
    bcc @size
    jsr gcon_wrap
    ldy #0
@send:
    lda gcon_word,y
    phy
    jsr gcon_emit
    ply
    iny
    cpy gcon_length
    bcc @send
    stz gcon_length
@done:
    rts

gcon_measure:
    sta gcon_input
    jsr gcon_metrics
    bcc :+
    ldx #0
    ldy #0
    lda #0
:   sta gcon_base
    stx gcon_width
    stz gcon_width+1
    sty gcon_tall
    rts
gcon_emit:
    cmp #13
    jeq gcon_break
    cmp #10
    jeq gcon_break
    pha
    jsr gcon_measure
    jsr gcon_fits
    bcs :+
    jsr gcon_wrap
    pla
    pha
    jsr gcon_measure
:   pla
    lda gcon_tall
    jsr gcon_room
    lda gcon_input
gcon_paint:
    pha
    lda gcon_x
    sta $02
    lda gcon_x+1
    sta $03
    clc
    lda gcon_y
    adc gcon_base
    sta $04
    stz $05
    pla
    jsr gcon_draw
gcon_advance:
    clc
    lda gcon_x
    adc gcon_width
    sta gcon_x
    lda gcon_x+1
    adc gcon_width+1
    sta gcon_x+1
    rts

gcon_image:
    gcon_enter
    ldx #5
:   lda $02,x
    sta gcon_pic,x
    dex
    bpl :-
    jsr gcon_flush
    lda gcon_pic+5
    jne @done
    lda gcon_pic+4
    beq @done
    lda gcon_pic+2
    ora gcon_pic+3
    beq @done
    lda gcon_span
    cmp gcon_pic+2
    lda gcon_span+1
    sbc gcon_pic+3
    bcc @done
    lda graph_window_end+2
    sec
    sbc graph_window_origin+2
    cmp gcon_pic+4
    bcc @done
    lda gcon_pic+2
    sta gcon_width
    lda gcon_pic+3
    sta gcon_width+1
    jsr gcon_wrap
    lda gcon_pic+2
    sta gcon_width
    lda gcon_pic+3
    sta gcon_width+1
    jsr gcon_fits
    bcc @done
    lda gcon_pic+4
    jsr gcon_room
    ldx #5
:   lda gcon_pic,x
    sta $06,x
    dex
    bpl :-
    lda gcon_x
    sta $02
    lda gcon_x+1
    sta $03
    lda gcon_y
    sta $04
    stz $05
    lda disk_transfer_bank
    pha
    lda gcon_bank
    sta disk_transfer_bank
    jsr graph_image_rom
    pla
    sta disk_transfer_bank
    jsr gcon_advance
@done:
    jmp gcon_leave

gcon_key:
    jsr gcon_keyboard
    cmp #0
    beq gcon_key
    rts
gcon_get:
    gcon_enter
    lda gcon_next
    cmp gcon_length_in
    jcc @send
    jsr gcon_flush
    stz gcon_next
    stz gcon_length_in
@key:
    jsr gcon_key
    cmp #13
    jeq @return
    cmp #$19
    beq @delete
    cmp #20
    beq @delete
    cmp #8
    beq @delete
    cmp #32
    bcc @key
    cmp #127
    bcs @key
    ; Console input is ASCII, independent of the BASIC text face.
    ldx key_shift
    bne :+
    cmp #'A'
    bcc :+
    cmp #'Z'+1
    bcs :+
    ora #$20
:   ldx gcon_length_in
    cpx #48
    bcs @key
    jsr gcon_measure
    jsr gcon_fits
    bcc @key
    ldx gcon_length_in
    lda gcon_width
    sta gcon_adv,x
    lda gcon_input
    sta gcon_line,x
    inc gcon_length_in
    jsr gcon_emit
    bra @key
@delete:
    ldx gcon_length_in
    beq @key
    dex
    stx gcon_length_in
    sec
    lda gcon_x
    sbc gcon_adv,x
    sta gcon_x
    lda gcon_x+1
    sbc #0
    sta gcon_x+1
    ldx #7
:   lda graph_window_origin,x
    pha
    dex
    bpl :-
    lda gcon_x
    sta graph_window_origin
    ldx gcon_length_in
    clc
    lda gcon_x
    adc gcon_adv,x
    sta graph_window_end
    lda gcon_x+1
    sta graph_window_origin+1
    adc #0
    sta graph_window_end+1
    lda gcon_y
    sta graph_window_origin+2
    clc
    adc gcon_height
    bcs :+
    cmp graph_window_end+2
    bcs :+
    sta graph_window_end+2
:   jsr graph_clear_window_rom
    ldx #0
:   pla
    sta graph_window_origin,x
    inx
    cpx #8
    bne :-
    jmp @key
@return:
    ldx gcon_length_in
    lda #13
    sta gcon_line,x
    inc gcon_length_in
    jsr gcon_break
@send:
    ldx gcon_next
    inc gcon_next
    lda gcon_line,x
    jmp gcon_leave
gcon_length_in = gcon_adv+48
