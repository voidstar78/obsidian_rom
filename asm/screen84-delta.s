; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Per-row inclusive byte bounds in the unused portion of the first image's
; tenth bank. The bitmap stops at $ABFF. A left bound of 160 means equal.
wide_dirty_left = $ac00
wide_dirty_right = $ae00
wide_pending = $b000
wide_pending_end = $c000

; The BASIC floating-point work area is idle during FLIP.
delta_collect = mb_ptr
delta_pending_end = mb_ptr+1
delta_pending_read = mb_ptr+3
delta_value = mb_ptr+5
delta_addr_low = mb_ptr+6
delta_addr_mid = mb_ptr+7
delta_addr_high = mb_ptr+8
wide_stride = 160
wide_empty = wide_stride

; Foreground drawing/FLIP aliases, used with system RAM temporarily unmapped.
delta_left = $c5
delta_right = $c7
delta_row = $c9
delta_base = $cb                ; 17-bit VRAM address of the start of the row
delta_first = $ce
delta_last = $cf
delta_active = $d0
delta_meta = $d1
delta_end = wide_byte_scratch

; Drawing-only aliases, disjoint from the row-marking scratch.
delta_fill = delta_base
delta_range_first = delta_base+1
delta_column = delta_active
wide_mask_zp = delta_end

wide_dirty_init:
    ldx #wide_empty
    ldy #0
    bra wide_dirty_set
wide_dirty_all:
    ldx #0
    ldy #wide_stride-1
wide_dirty_set:
    lda wide_first
    clc
    adc #wide_page_banks-1
    sta $00
    sty delta_last
    ldy #0
@loop:
    txa
    sta wide_dirty_left,y
    sta wide_dirty_left+$100,y
    lda delta_last
    sta wide_dirty_right,y
    sta wide_dirty_right+$100,y
    iny
    bne @loop
    stz $00
    rts

wide_dirty_mark:
    sta delta_first
    ldy wide_scan+1
    jsr wide_dirty_pointers
    lda wide_first
    clc
    adc #wide_page_banks-1
    ldy wide_scan
    sta $00
    lda delta_first
    cmp (delta_left),y
    bcs :+
    sta (delta_left),y
:
    lda delta_last
    cmp (delta_right),y
    bcc :+
    sta (delta_right),y
:
    stz $00
    rts

wide_packed_column:
    ldx bitmap_x0+1
    lda bitmap_x0
    lsr a
    lsr a
    ora wide_x_pages,x
    rts

wide_dirty_pointers:
    stz delta_left
    stz delta_right
    tya
    ora #>wide_dirty_left
    sta delta_left+1
    tya
    ora #>wide_dirty_right
    sta delta_right+1
    rts

wide_wait_blank:
@visible:
    bit $9f26
    bvc @blank
    lda $9f28
    cmp #<480
    bcs @visible
@blank:
    bit $9f26
    bvc @blank
    lda $9f28
    cmp #<480
    bcc @blank
    rts

wide_delta_copy:
    lda wide_first
    clc
    adc #wide_page_banks-1
    sta delta_meta
    stz delta_row
    stz delta_row+1
    stz delta_base
    stz delta_base+1
    stz delta_base+2
    ldy #0
    jsr wide_dirty_pointers
@row:
    lda delta_meta
    sta $00
    ldy delta_row
    lda (delta_left),y
    cmp #wide_empty
    beq @next
    tax
    lda (delta_right),y
    inc a
    sta delta_end
    stz $00
    jsr wide_delta_row
    bcs @done
    lda delta_meta
    sta $00
    ldy delta_row
    lda delta_first
    sta (delta_left),y
    lda delta_last
    sta (delta_right),y
@next:
    clc
    lda delta_base
    adc #wide_stride
    sta delta_base
    bcc :+
    inc delta_base+1
    bne :+
    inc delta_base+2
:
    inc delta_row
    bne @limit
    inc delta_row+1
    ldy delta_row+1
    jsr wide_dirty_pointers
@limit:
    lda delta_row+1
    beq @row
    lda delta_row
    cmp #<480
    bne @row
    clc
@done:
    stz $00
    rts

; DATA0 reads the displayed bytes, DATA1 writes only consecutive runs that
; differ. Neither logical RAM image is changed. A row retains the new first
; and last difference so the next swap can restore those same positions.
wide_delta_row:
    stz $9f25
    jsr wide_delta_port
    sta delta_active            ; bit 0 of the starting VRAM address high
    lda $9f20
    sta wide_copy_ptr
    lda $9f21
    and #$1f
    ora #$a0
    sta wide_copy_ptr+1
    lda $9f21
    asl a
    rol delta_active
    asl a
    rol delta_active
    asl a
    rol delta_active
    clc
    lda delta_active
    adc wide_back
    sta $00
    lda #wide_empty
    sta delta_first
    stz delta_last
    stz delta_active
@compare:
    lda (wide_copy_ptr)
    cmp $9f23
    beq @same
    ldy delta_collect
    beq @stream
    jsr wide_queue_byte
    bcs @done
    bra @record
@stream:
    ldy delta_active
    bne @emit
    pha
    lda #1
    sta delta_active
    sta $9f25
    jsr wide_delta_port
    pla
@emit:
    sta $9f24
@record:
    stx delta_last
    ldy delta_first
    cpy #wide_empty
    bne @advance
    stx delta_first
    bra @advance
@same:
    stz delta_active
@advance:
    inc wide_copy_ptr
    bne @next
    inc wide_copy_ptr+1
    bit wide_copy_ptr+1
    bvc @next
    lda #$a0
    sta wide_copy_ptr+1
    inc $00
@next:
    inx
    cpx delta_end
    bne @compare
    clc
@done:
    rts

; Set the selected port at row base + byte column X, incrementing by one.
; Return the VRAM bank bit in A.
wide_delta_port:
    txa
    clc
    adc delta_base
    sta $9f20
    lda delta_base+1
    adc #0
    sta $9f21
    lda delta_base+2
    adc #0
    ora #$10
    sta $9f22
    and #1
    rts

; Build an address/value list in the first image's last bank. If it fills,
; every row already narrowed still covers all of its differences because
; preparation has left the displayed bitmap untouched.
wide_prepare_delta:
    lda #>wide_pending
    sta delta_pending_end+1
    stz delta_pending_end
    lda #1
    sta delta_collect
    jmp wide_delta_copy

wide_queue_byte:
    ldy delta_pending_end+1
    cpy #>wide_pending_end
    bcs @full
    sta delta_value
    txa
    clc
    adc delta_base
    sta delta_addr_low
    lda delta_base+1
    adc #0
    sta delta_addr_mid
    lda delta_base+2
    adc #0
    sta delta_addr_high
    lda $00
    pha
    lda delta_meta
    sta $00
    stz delta_pending_read
    lda delta_pending_end+1
    sta delta_pending_read+1
    ldy delta_pending_end
    lda delta_addr_low
    sta (delta_pending_read),y
    iny
    lda delta_addr_mid
    sta (delta_pending_read),y
    iny
    lda delta_addr_high
    sta (delta_pending_read),y
    iny
    lda delta_value
    sta (delta_pending_read),y
    iny
    sty delta_pending_end
    bne :+
    inc delta_pending_end+1
:
    pla
    sta $00
    clc
@full:
    rts

; All address/value records are four bytes. Reuse the read pointer's
; low byte as a zero base, with Y indexing each banked 256-byte block.
wide_commit_delta:
    stz $9f25
    stz delta_pending_read
    lda #>wide_pending
    sta delta_pending_read+1
    lda delta_meta
    sta $00
    ldy #0
@check:
    cpy delta_pending_end
    bne @write
    lda delta_pending_read+1
    cmp delta_pending_end+1
    beq @done
@write:
    lda (delta_pending_read),y
    sta $9f20
    iny
    lda (delta_pending_read),y
    sta $9f21
    iny
    lda (delta_pending_read),y
    sta $9f22
    iny
    lda (delta_pending_read),y
    sta $9f23
    iny
    bne @check
    inc delta_pending_read+1
    bra @check
@done:
    stz $00
    rts
