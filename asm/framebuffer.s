; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Public RAM vectors and matching default targets in banks 0 and 4.
fb_init_vector = $02e4
fb_info_vector = $02e6
fb_palette_vector = $02e8
fb_next_vector = $02ec
fb_position_vector = $02ea
fb_get_vector = $02ee
fb_get_pixels_vector = $02f0
fb_set_vector = $02f2
fb_set_pixels_vector = $02f4
fb_pattern_vector = $02f6
fb_opaque_vector = $02f8
fb_fill_vector = $02fa
fb_filter_vector = $02fc
fb_move_vector = $02fe

; Mirror the default vector targets in the BASIC ROM, where native SYS
; clients can call the same public entries without changing banks.
fb_default_position = $fe90
fb_default_get = fb_default_position+3
fb_default_set = fb_default_get+3
fb_default_get_pixels = $fda7
fb_default_set_pixels = fb_default_get_pixels+7

.macro fb_public_entries
    jmp (fb_init_vector)      ; $FEF6
    jmp (fb_info_vector)      ; $FEF9
    jmp (fb_palette_vector)   ; $FEFC
    jmp (fb_position_vector)  ; $FEFF
    jmp (fb_next_vector)       ; $FF02
    jmp (fb_get_vector)       ; $FF05
    jmp (fb_get_pixels_vector) ; $FF08
    jmp (fb_set_vector)       ; $FF0B
    jmp (fb_set_pixels_vector) ; $FF0E
    jmp (fb_pattern_vector)    ; $FF11
    jmp (fb_opaque_vector)     ; $FF14
    jmp (fb_fill_vector)       ; $FF17
    jmp (fb_filter_vector)     ; $FF1A
    jmp (fb_move_vector)       ; $FF1D
.endmacro

.macro fb_default_targets position_gate, get_impl, set_impl
    jmp position_gate
    jmp get_impl
    jmp set_impl
.endmacro

.macro fb_pixel_access get_impl, set_impl
get_impl:
    php
    lda $9f23
    plp
    rts
set_impl:
    sta $9f23
    rts
.endmacro

.segment "FB_JUMPS"
fb_public_entries
.segment "BASIC_FB_JUMPS"
fb_public_entries

.segment "FB_DEFAULTS"
fb_default_targets fb_position, fb_get, fb_set
.segment "BASIC_FB_DEFAULTS"
fb_default_targets fb_position_basic, fb_get_basic, fb_set_basic

; Shared RAM vectors call these bank-identical gates directly.
.segment "FB_BULK_DEFAULTS"
rom_gate fb_get_pixels, fb_get_pixels_rom, 8
rom_gate fb_set_pixels, fb_set_pixels_rom, 8
.assert fb_get_pixels = fb_default_get_pixels, lderror, "FB get gate"
.assert fb_set_pixels = fb_default_set_pixels, lderror, "FB set gate"
.segment "CODE"
rom_gate fb_position, fb_position_rom, 8
fb_pixel_access fb_get, fb_set

rom_gate fb_install_vectors, fb_install_rom, 8
.segment "GRAPHICS_CORE"
fb_install_rom:
    lda #<fb_filter
    sta fb_filter_vector
    lda #>fb_filter
    sta fb_filter_vector+1
    lda #<fb_move
    sta fb_move_vector
    lda #>fb_move
    sta fb_move_vector+1
    lda #<fb_fill
    sta fb_fill_vector
    lda #>fb_fill
    sta fb_fill_vector+1
    lda #<fb_pattern
    sta fb_pattern_vector
    lda #<fb_opaque
    sta fb_opaque_vector
    lda #>fb_pattern
    sta fb_pattern_vector+1
    sta fb_opaque_vector+1
    lda #$4c
    sta usr_jump
    lda #<usr_unset
    sta usr_jump+1
    lda #>usr_unset
    sta usr_jump+2
    lda #<fb_next
    sta fb_next_vector
    lda #>fb_next
    sta fb_next_vector+1
    lda #<fb_init
    sta fb_init_vector
    lda #<fb_info
    sta fb_info_vector
    lda #<fb_palette
    sta fb_palette_vector
    lda #>fb_info
    sta fb_init_vector+1
    sta fb_info_vector+1
    sta fb_palette_vector+1
    lda #<fb_default_position
    sta fb_position_vector
    lda #<fb_default_get
    sta fb_get_vector
    lda #<fb_default_set
    sta fb_set_vector
    lda #>fb_default_position
    sta fb_position_vector+1
    sta fb_get_vector+1
    sta fb_set_vector+1
    lda #<fb_default_get_pixels
    sta fb_get_pixels_vector
    lda #<fb_default_set_pixels
    sta fb_set_pixels_vector
    lda #>fb_default_get_pixels
    sta fb_get_pixels_vector+1
    sta fb_set_pixels_vector+1
    rts

.segment "BASIC_FB_BULK_DEFAULTS"
rom_gate fb_get_pixels_basic, fb_get_pixels_rom, 8
rom_gate fb_set_pixels_basic, fb_set_pixels_rom, 8
.assert fb_get_pixels_basic = fb_default_get_pixels, lderror, "BASIC FB get gate"
.assert fb_set_pixels_basic = fb_default_set_pixels, lderror, "BASIC FB set gate"
.segment "BASIC_CORE"
rom_gate fb_position_basic, fb_position_rom, 8
fb_pixel_access fb_get_basic, fb_set_basic

.segment "GRAPHICS_CORE"
; Use VERA port 0 as the direct-access cursor. Valid coordinates are
; within the default 320x240 bitmap. Y*320 = Y*256 + Y*64.
; Save the row start independently of the auto-incrementing port.
fb_row_start = $bc74
.assert fb_row_start >= basic_executing_line+2, error, "cursor overlaps loops"
.assert fb_row_start+3 <= continue_loops, error, "cursor overlaps CONT"
fb_position_rom:
    phy
    cld
    stz $9f25
    lda graph_r0+2
    lsr
    lsr
    tay
    lda graph_r0+2
    and #3
    lsr
    ror
    ror
    and #$c0
    clc
    adc graph_r0
    sta $9f20
    tya
    adc graph_r0+1
    clc
    adc graph_r0+2
    sta $9f21
    lda #$10
    adc #0
    sta $9f22
    lda $00
    pha
    stz $00
    lda $9f20
    sta fb_row_start
    lda $9f21
    sta fb_row_start+1
    lda $9f22
    and #1
    sta fb_row_start+2
    pla
    sta $00
    ply
    rts

; Use the caller's selected RAM bank. Full pages use indexed indirect
; addressing and the high byte of r0 advances after each 256 pixels.
; r1 supplies the exact count, with zero doing no I/O.
.macro fb_transfer_pixels routine, to_vram
routine:
    lda graph_r0+2
    ora graph_r0+3
    beq @done
    phy
    lda graph_r0+1
    pha
    lda graph_r0+3
    pha
    ldy #0
    ldx graph_r0+2
    bne @pixel
    dec graph_r0+3
@pixel:
    .if to_vram
        lda (graph_r0),y
        sta $9f23
    .else
        lda $9f23
        sta (graph_r0),y
    .endif
    iny
    bne :+
    inc graph_r0+1
:
    dex
    bne @pixel
    lda graph_r0+3
    beq @restore
    dec graph_r0+3
    bra @pixel
@restore:
    pla
    sta graph_r0+3
    pla
    sta graph_r0+1
    ply
@done:
    rts
.endmacro

fb_transfer_pixels fb_set_pixels_rom, 1
fb_transfer_pixels fb_get_pixels_rom, 0

.macro fb_config info, palette
info:
    lda #<320
    sta graph_r0
    lda #>320
    sta graph_r0+1
    lda #240
    sta graph_r0+2
    stz graph_r0+3
    lda #8
    rts
rom_gate palette, fb_palette_rom, 8
.endmacro
.segment "FB_CONFIG"
fb_config fb_info, fb_palette
rom_gate fb_init, fb_init_rom, 8
.segment "BASIC_FB_CONFIG"
fb_config fb_basic_info, fb_basic_palette
rom_gate fb_basic_init, fb_init_rom, 8
.assert fb_basic_init = fb_init, lderror, "FB init vector mismatch"
.assert fb_basic_info = fb_info, lderror, "FB info vector mismatch"
.assert fb_basic_palette = fb_palette, lderror, "FB palette vector mismatch"

.segment "GRAPHICS_CORE"
; Auto-increment through the palette, wrapping at entry 255 rather
; than writing sprite attributes. X=0 naturally copies 256 words.
fb_palette_rom:
    stz $9f25
    asl
    sta $9f20
    lda #$fa
    bcc :+
    inc a
:
    sta $9f21
    lda #$11
    sta $9f22
    lda graph_r0+1
    pha
    ldy #0
@color:
    lda (graph_r0),y
    sta $9f23
    iny
    lda (graph_r0),y
    sta $9f23
    iny
    bne :+
    inc graph_r0+1
:
    dex
    beq @done
    lda $9f21
    cmp #$fc
    bne @color
    lda #$fa
    sta $9f21
    bra @color
@done:
    pla
    sta graph_r0+1
    rts

.segment "FB_STEP"
rom_gate fb_next, fb_next_rom, 8
.segment "BASIC_FB_STEP"
rom_gate fb_next_basic, fb_next_rom, 8
.assert fb_next = fb_next_basic, lderror, "FB cursor target mismatch"
.segment "GRAPHICS_CORE"
fb_next_rom:
    lda $00
    pha
    stz $00
    stz $9f25
    cld
    clc
    lda fb_row_start
    adc #<320
    sta fb_row_start
    sta $9f20
    lda fb_row_start+1
    adc #>320
    sta fb_row_start+1
    sta $9f21
    lda fb_row_start+2
    adc #0
    and #1
    sta fb_row_start+2
    ora #$10
    sta $9f22
    pla
    sta $00
    rts

.segment "FB_MASK"
rom_gate fb_pattern, fb_pattern_rom, 8
rom_gate fb_opaque, fb_opaque_rom, 8
.segment "BASIC_FB_MASK"
rom_gate basic_fb_pattern, fb_pattern_rom, 8
rom_gate basic_fb_opaque, fb_opaque_rom, 8
.assert fb_pattern = basic_fb_pattern, lderror, "pattern vector mismatch"
.assert fb_opaque = basic_fb_opaque, lderror, "opaque vector mismatch"

.segment "GRAPHICS_CORE"
; Default framebuffer uses DATA0 with increment 1. Reading instead
; of writing advances the VERA cursor over each transparent pixel.
fb_pattern_rom:
    .repeat 8
        asl
        bcc :+
        stx $9f23
        bra :++
:
        bit $9f23
:
    .endrepeat
    rts
; Stock R49 uses A for the write mask and r0L for the color bits.
fb_opaque_rom:
    .repeat 8
        asl
        bcc :++
        asl $02
        bcc :+
        stx $9f23
        bra :+++
:
        sty $9f23
        bra :++
:
        asl $02
        bit $9f23
:
    .endrepeat
    rts
.segment "CODE"

.segment "FB_FILL"
rom_gate fb_fill, fb_fill_rom, 8
.segment "BASIC_FB_FILL"
rom_gate basic_fb_fill, fb_fill_rom, 8
.assert fb_fill = basic_fb_fill, lderror, "FB fill vector mismatch"

.segment "GRAPHICS_CORE"
; The default framebuffer cursor is VERA address 0. For arbitrary strides,
; hold the hardware cursor and add the full 16-bit step modulo 128 KiB.
fb_fill_rom:
    cld
    stz $9f25
    ldy graph_r0
    ldx graph_r0+1
    cpy #0
    bne :+
    cpx #0
    beq @done
:
    pha
    lda graph_r0+3
    bne @stride
    lda graph_r0+2
    cmp #2
    bcs @stride
    lda $9f22
    and #1
    ora #$10
    sta $9f22
    pla
@linear:
    sta $9f23
    cpy #1
    dey
    bcs :+
    dex
:
    cpy #0
    bne @linear
    cpx #0
    bne @linear
@done:
    rts
@stride:
    lda $9f22
    and #1
    sta $9f22
@next:
    pla
    sta $9f23
    pha
    clc
    lda $9f20
    adc graph_r0+2
    sta $9f20
    lda $9f21
    adc graph_r0+3
    sta $9f21
    lda $9f22
    adc #0
    and #1
    sta $9f22
    cpy #1
    dey
    bcs :+
    dex
:
    cpy #0
    bne @next
    cpx #0
    bne @next
    ora #$10
    sta $9f22
    pla
    rts

.segment "FB_MOVE"
rom_gate fb_move, fb_move_rom, 8
.segment "BASIC_FB_MOVE"
rom_gate fb_move_basic, fb_move_rom, 8
.assert fb_move = fb_move_basic, lderror, "FB move vector mismatch"

.segment "GRAPHICS_CORE"
; Forward-only copy between two independent VERA address ports.
; Default 320x240 bitmap. Coordinates are in bounds by caller contract.
fb_move_rom:
    cld
    lda graph_r0+8
    ora graph_r0+9
    beq @done
    stz $9f25
    ldx #0
    jsr @address
    lda #1
    sta $9f25
    ldx #4
    jsr @address
    stz $9f25
    ldx graph_r0+9
    ldy graph_r0+8
@copy:
    lda $9f23
    sta $9f24
    cpy #1
    dey
    bcs :+
    dex
:
    cpy #0
    bne @copy
    cpx #0
    bne @copy
@done:
    rts
@address:
    lda graph_r0+2,x
    lsr
    lsr
    tay
    lda graph_r0+2,x
    and #3
    lsr
    ror
    ror
    and #$c0
    clc
    adc graph_r0,x
    sta $9f20
    tya
    adc graph_r0+1,x
    clc
    adc graph_r0+2,x
    sta $9f21
    lda #$10
    adc #0
    sta $9f22
    rts

.segment "FB_FILTER"
rom_gate fb_filter, fb_filter_rom, 8
.segment "BASIC_FB_FILTER"
rom_gate fb_filter_basic, fb_filter_rom, 8
.assert fb_filter = fb_filter_basic, lderror, "FB filter vector mismatch"
.segment "GRAPHICS_CORE"
; Mirror address 0 to port 1. Read via 0 and replace via 1, leaving
; the public cursor just beyond the range. The callback lives in RAM.
; R49 probes select the callback through r1 and the count through r0.
fb_filter_rom:
    ldy graph_r0
    ldx graph_r0+1
    cpy #0
    bne :+
    cpx #0
    beq @done
:
    stz $9f25
    lda $9f22
    pha
    lda $9f21
    pha
    lda $9f20
    pha
    lda #1
    sta $9f25
    pla
    sta $9f20
    pla
    sta $9f21
    pla
    sta $9f22
    stz $9f25
@next:
    phx
    phy
    lda $9f23
    jsr @apply
    sta $9f24
    ply
    plx
    cpy #1
    dey
    bcs :+
    dex
:
    cpy #0
    bne @next
    cpx #0
    bne @next
@done:
    rts
@apply:
    jmp (graph_r0+2)
