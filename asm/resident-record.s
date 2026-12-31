; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Program records contain X16 wire tokens. Text-only consumers borrow a
; single decoded line in system bank zero. DATA scans the original bytes.
resident_text = val_buffer
resident_mode = save_scratch+37
resident_input = save_scratch+38
crunch_hint = save_scratch+39

.segment "CODE"
basic_record_view:
    jsr basic_record_body
    jmp resident_expand
rom_gate resident_expand, resident_expand_rom, 11
rom_gate resident_run_view, resident_run_view_rom, 11
rom_gate crunch_statement, crunch_statement_rom, 11
rom_gate crunch_edit_body, crunch_edit_body_rom, 11

.segment "LIST_UI"
rom_gate crunch_lex, save_tokenize, 2
crunch_edit_body_rom:
    lda basic_record_text
    sta basic_pointer
    lda basic_record_text+1
    sta basic_pointer+1
    jsr crunch_lex
    ldx save_line_length
    stz save_line_buffer,x
    lda #<save_line_buffer
    sta basic_record_text
    lda #>save_line_buffer
    sta basic_record_text+1
    txa
    clc
    adc #5
    tax
    rts

.segment "DOS_TAIL"
crunch_save_terminator:
    ldy save_line_length
    lda #0
    sta save_line_buffer,y
    rts

.segment "LIST_UI"
rom_gate resident_extension_name, keyword_list, 2

; Generate absolute-indexed copies for the interpreter and the text view.
; Both share the spelling tables and keep Y as the resident input index.
.macro resident_decoder entry, destination
entry:
    phx
    phy
    lda a:save_src
    pha
    lda a:save_src+1
    pha
    stz resident_mode
    ldx #0
    ldy #0
@next:
    lda (basic_pointer),y
    jeq @finish
    bmi @token
    cmp #'"'
    beq @quote
@emit:
    sta destination,x
    inx
    jeq @full
    iny
    bne @next
    jmp @finish
@quote:
    sta destination,x
    inx
    jeq @full
    iny
@quoted:
    lda (basic_pointer),y
    jeq @finish
    sta destination,x
    inx
    jeq @full
    iny
    cmp #'"'
    bne @quoted
    bra @next
@token:
    cmp #$FF
    beq @emit
    cmp #$CE
    beq @extension
    phy
    and #$7F
    tay
    lda crunch_literals,y
    beq @keyword
    ply
    bra @emit
@keyword:
    cpy #$03
    bne :+
    lda #1
    sta resident_mode
:
    cpy #$0F
    bne :+
    lda #2
    sta resident_mode
:
    lda crunch_base_lo,y
    sta a:save_src
    lda crunch_base_hi,y
    ply
    iny
    sty resident_input
    jmp @word
@extension:
    iny
    lda (basic_pointer),y
    jeq @finish
    iny
    sty resident_input
    cmp #$C1
    bcc :+
    cmp #$CF
    bcs :+
    clc
    adc #$0F
:
    reject_foreign_keyword @builtin
    ldy basic_hook_list+1
    jeq @unknown
    phx
    jsr resident_extension_name
    plx
    jcc @unknown
    sta a:save_src
    sty a:save_src+1
    ldy #0
@custom:
    lda (save_src),y
    jeq @resume
    sta destination,x
    inx
    jeq @full
    iny
    bne @custom
    jmp @full
@builtin:
    sec
    sbc #$60
    cmp #$82
    jcs @unknown
    tay
    lda crunch_extended_lo,y
    sta a:save_src
    lda crunch_extended_hi,y
@word:
    jeq @unknown
    sta a:save_src+1
    ldy #0
@spell:
    lda (save_src),y
    bmi @last
    sta destination,x
    inx
    jeq @full
    iny
    bra @spell
@last:
    and #$7F
    sta destination,x
    inx
    jeq @full
    ldy resident_input
    lda resident_mode
    beq @plain
    cmp #1
    beq @data
@comment:
    lda (basic_pointer),y
    beq @finish
    sta destination,x
    inx
    jeq @full
    iny
    bra @comment
@data:
    lda (basic_pointer),y
    beq @finish
    cmp #':'
    beq @data_end
    cmp #'"'
    beq @data_quote
    sta destination,x
    inx
    jeq @full
    iny
    bra @data
@data_quote:
    sta destination,x
    inx
    jeq @full
    iny
@data_string:
    lda (basic_pointer),y
    beq @finish
    sta destination,x
    inx
    jeq @full
    iny
    cmp #'"'
    bne @data_string
    bra @data
@data_end:
    stz resident_mode
    jmp @emit
@unknown:
    lda #'?'
    sta destination,x
    inx
    jeq @full
@resume:
    ldy resident_input
@plain:
    jmp @next
@full:
    dex
@finish:
    stz destination,x
    lda #<destination
    sta basic_pointer
    lda #>destination
    sta basic_pointer+1
    pla
    sta a:save_src+1
    pla
    sta a:save_src
    ply
    plx
    rts
.endmacro

resident_decoder resident_expand_rom, resident_text
resident_decoder resident_run_decode, basic_line

resident_run_view_rom:
    stz crunch_hint
    lda basic_hook_execute+1
    bne @decode
    jsr resident_operand_statement
    bcs @handled
    bne @handled
    lda basic_resume
    bne @decode
    ldy #0
@spaces:
    lda (basic_pointer),y
    cmp #' '
    bne @first
    iny
    bra @spaces
@first:
    cmp #$80
    bcc @decode
    cmp #$CE
    beq @extended
    cmp #$99
    bne @base
    ; A literal # after the PRINT token is accepted as PRINT# by BASIC.
    pha
    iny
    lda (basic_pointer),y
    cmp #'#'
    bne :+
    pla
    jmp @decode
:
    pla
@base:
    and #$7F
    tay
    lda crunch_handler_base,y
    bra @store
@extended:
    iny
    lda (basic_pointer),y
    sec
    sbc #$80
    cmp #$62
    bcs @decode
    tay
    lda crunch_handler_extended,y
@store:
    sta crunch_hint
@decode:
    jsr resident_run_decode
    lda #0
    clc
@handled:
    rts

crunch_statement_rom:
    ldy crunch_hint
    stz crunch_hint
    lda crunch_handler_lo,y
    sta a:statement_vector
    lda crunch_handler_hi,y
    sta a:statement_vector+1
    txa
    clc
    adc crunch_handler_len,y
    tax
    rts

.include "resident-tokens.inc"
