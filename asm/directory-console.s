; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
directory_quote_column = 5
directory_type_column = 24

.segment "DOS_CORE"

directory_console_overlay:
    jsr file_call_directory_build
directory_render:
    bcs @missing
    lda #2
    sta dir_read
@line:
    jsr file_call_directory_byte
    bcs @missing
    sta num_twice
    jsr file_call_directory_byte
    ora num_twice
    beq @ready
    jsr file_call_directory_byte
    sta num_value
    jsr file_call_directory_byte
    sta num_value+1
    jsr file_call_num_print_unsigned
    jsr file_call_directory_byte
    cmp #34
    bne @plain

    ; Stock R49 starts file quotes in column 6 (one-based).
    ldx #directory_quote_column
    jsr directory_pad
    lda #34
    jsr file_call_console_putc
@name:
    jsr file_call_directory_byte
    beq @newline
    cmp #34
    beq @close
    jsr file_call_console_putc
    bra @name
@close:
    jsr file_call_console_putc

    ; Consume the generated stream's separator and render at least one
    ; space, with type at column 25 when the quoted name fits.
    jsr file_call_directory_byte
    lda #' '
    jsr file_call_console_putc
    ldx #directory_type_column
    jsr directory_pad
@text:
    jsr file_call_directory_byte
@body_byte:
    cmp #0
    beq @newline
    cmp #$20
    bcc @text
    jsr file_call_console_putc
    bra @text
@plain:
    pha
    lda #' '
    jsr file_call_console_putc
    pla
    bra @body_byte
@newline:
    jsr file_call_console_end_statement
    bra @line
@missing:
    ldx #0
@error:
    lda file_directory_error,x
    beq @ready
    jsr file_call_console_putc
    inx
    bra @error
@ready:
    lda basic_running
    bne @done
    ldx #0
@prompt:
    lda file_basic_ready_text,x
    beq @done
    jsr file_call_console_putc
    inx
    bra @prompt
@done:
    rts

; X is the zero-based goal column. console_putc preserves X.
directory_pad:
    cpx screen_width
    bcs @done
    cpx screen_column
    bcc @done
    beq @done
    lda #' '
    jsr file_call_console_putc
    bra directory_pad
@done:
    rts


basic_dos_statement:
    ldy #0
@word:
    lda basic_line,x
    cmp file_basic_dos_word,y
    jne @invalid
    inx
    iny
    cpy #3
    bne @word
    jsr file_call_basic_spaces
    cmp #0
    jeq @status
    cmp #34
    jne @invalid
    inx
    stx basic_digit
    lda #2
    jsr file_scan_quoted
    jcs @invalid
    sty basic_times_two
    jsr file_call_basic_spaces
    cmp #0
    jne @invalid
    lda basic_times_two
    cmp #1
    bne @change
    ldx basic_digit
    lda basic_line,x
    cmp #'$'
    bne @change
    jsr directory_console_overlay
    clc
    rts
@change:
    lda #<basic_line
    clc
    adc basic_digit
    tax
    lda #>basic_line
    adc #0
    tay
    lda basic_times_two
    jsr file_call_kernal_setnam
    lda load_name_length
    cmp #3
    bne :+
    lda (load_name_pointer)
    cmp #'$'
    bne :+
    ldy #1
    lda (load_name_pointer),y
    cmp #'='
    jne @invalid
    iny
    lda (load_name_pointer),y
    and #$5f
    cmp #'C'
    jne @invalid
    stz command_reply
    stz position_reply
    jsr cwd_console
    jsr directory_render
    clc
    rts
:
    ldy #0
    lda (load_name_pointer),y
    and #$5f
    cmp #'F'
    beq @modify
    cmp #'L'
    beq @modify
    cmp #'M'
    beq @modify
    cmp #'C'
    bne :+
    iny
    lda (load_name_pointer),y
    and #$5f
    cmp #'D'
    bne @modify
    bra @cd
:
    cmp #'S'
    beq @modify
    cmp #'R'
    beq @modify
    cmp #'U'
    bne @cd
    jsr file_call_dos_sd_burst
    bra @result
@cd:
    jsr file_call_fat_cd_command
@result:
    jcs @invalid
    ldx #0
@prompt:
    lda file_basic_ready_text,x
    beq @done
    jsr file_call_console_putc
    inx
    bra @prompt
@done:
    clc
    rts
@modify:
    jsr file_call_fat_cd_command
    jcs @invalid
@status:
    stz basload_status_cursor
    stz dir_status
@status_byte:
    jsr read_dos_status
    pha
    jsr file_call_console_putc
    pla
    cmp #13
    bne @status_byte
    jsr basic_transfer_end
    stz command_reply
    stz position_reply
    stz dir_status
    clc
    rts
@invalid:
    sec
    rts


.segment "DOS_CORE"
seq_bad:
    sec
    rts

; Ordinary input owns the live FAT cursor; directory streams still own
; long-name output scratch. Protect the cursor during disk writes.
seq_open:
    ldx #0
    bra seq_with_reader
seq_close:
    ldx #2
    bra seq_with_reader
seq_emit_flush:
    ldx #4
seq_with_reader:
    lda stream_lfn
    beq @dispatch
    .repeat 4, i
        lda fat_cluster+i
        pha
        lda fat_sector+i
        pha
    .endrepeat
    lda fat_offset
    pha
    lda fat_eoc
    pha
    jsr @dispatch
    php
    pla
    tay
    pla
    sta fat_eoc
    pla
    sta fat_offset
    .repeat 4, i
        pla
        sta fat_sector+3-i
        pla
        sta fat_cluster+3-i
    .endrepeat
    phy
    jsr seq_reload_reader
    bcc @restore_status
    pla
    lda #$42
    sta dir_status
    sec
    rts
@restore_status:
    plp
    rts
@dispatch:
    jmp (seq_reader_ops,x)
seq_reader_ops:
    .addr seq_open_body, seq_close_body, seq_emit_flush_body

rom_gate seq_reload_reader, stream_reload_rom, 12

seq_open_body:
    lda fat_enabled
    jeq seq_bad
    lda seq_lfn
    ora browse_lfn
    jne seq_bad
    lda dir_open_file
    beq :+
    lda stream_lfn
    jeq seq_bad
:
    lda load_logical_file
    jeq seq_bad
    lda load_device
    cmp #8
    jne seq_bad
    stz seq_replace
    lda load_name_length
    jeq seq_bad
    ldy #0
    jsr seq_name_byte
    cmp #'@'
    bne @scan
    iny
    cpy load_name_length
    jcs seq_bad
    jsr seq_name_byte
    cmp #'0'
    bne @colon
    iny
    cpy load_name_length
    jcs seq_bad
    jsr seq_name_byte
@colon:
    cmp #':'
    jne seq_bad
    inc seq_replace
    iny
    cpy load_name_length
    jcs seq_bad
    tya
    clc
    adc load_name_pointer
    sta load_name_pointer
    bcc :+
    inc load_name_pointer+1
:
    tya
    eor #$ff
    sec
    adc load_name_length
    sta load_name_length
    ldy #0
@scan:
    cpy load_name_length
    jeq @name
    jsr seq_name_byte
    cmp #','
    beq @suffix
    iny
    bra @scan
@suffix:
    tya
    pha
    ; Append accepts a single type field or SEQ, followed by ,A.
    ldy load_name_length
    dey
    jsr seq_name_byte
    and #$df
    cmp #'A'
    bne @write
    dey
    jsr seq_name_byte
    cmp #','
    jne seq_bad_suffix
    tya
    sec
    tsx
    sbc $0101,x
    cmp #2
    beq @append
    cmp #4
    jne seq_bad_suffix
    dey
    jsr seq_name_byte
    and #$df
    cmp #'Q'
    jne seq_bad_suffix
    dey
    jsr seq_name_byte
    and #$df
    cmp #'E'
    jne seq_bad_suffix
    dey
    jsr seq_name_byte
    and #$df
    cmp #'S'
    jne seq_bad_suffix
@append:
    pla
    sta load_name_length
    jeq seq_bad
    lda #3
    sta seq_replace
    jmp seq_begin_output
@write:
    pla
    tay
    pha
    iny
    jsr seq_name_byte
    and #$df
    cmp #'P'
    beq @program_type
    cmp #'S'
    jne seq_bad_suffix
    iny
    jsr seq_name_byte
    cmp #','
    beq @write_mode
    and #$df
    cmp #'E'
    jne seq_bad_suffix
    iny
    jsr seq_name_byte
    and #$df
    cmp #'Q'
    jne seq_bad_suffix
    iny
    jsr seq_name_byte
    cmp #','
    jne seq_bad_suffix
    bra @write_mode
@program_type:
    iny
    jsr seq_name_byte
    cmp #','
    jne seq_bad_suffix
@write_mode:
    iny
    jsr seq_name_byte
    and #$df
    cmp #'W'
    jne seq_bad_suffix
    iny
    cpy load_name_length
    jne seq_bad_suffix
    pla
    sta load_name_length
@name:
    stz command_reply
    stz position_reply
    jsr seq_open_path
    bcc @opened
    lda command_reply
    cmp #11
    jne seq_bad
    ; A failed write leaves a closable channel and a DOS error.
    lda #4
    sta seq_replace
    jmp seq_begin_output
@opened:
    rts
rom_gate seq_resolve_parent, fat_resolve_leaf, 3
; Before publishing, the old-chain field holds the destination directory.
; CLOSE installs that directory before the field is reused for the old file.
seq_parent = seq_old
seq_open_path:
    lda load_name_length
    pha
    lda load_name_pointer
    pha
    lda load_name_pointer+1
    pha
    ldx #3
@save:
    lda fat_cwd,x
    pha
    dex
    bpl @save
    jsr seq_resolve_parent
    stz fat_want_dir
    bcs seq_restore_open_path
    fat_copy fat_cwd, seq_parent
    jsr seq_open_leaf
seq_restore_open_path:
    .repeat 4, i
        pla
        sta fat_cwd+i
    .endrepeat
    pla
    sta load_name_pointer+1
    pla
    sta load_name_pointer
    pla
    sta load_name_length
    rts

seq_open_leaf:
    ; Stock cards can store even an 8.3 spelling under a different alias.
    ; Reject duplicates and replace by the visible name when present.
    jsr file_call_load_short_name
    php
    jsr seq_long_open
    bcc :+
    plp
    jmp seq_bad
:
    plp
    bcs @long
    lda sl_matched
    beq seq_open_named
@long:
    stz load_name              ; zero cannot begin a live short entry
    bra seq_begin_output
seq_open_named:
    ; Validate the destination before accepting bytes, but defer allocation.
    lda seq_replace
    sta save_replace
    jsr save_directory
    jcs seq_bad
seq_begin_output:
    ldx #3
@clear:
    stz info_pending,x
    stz seq_first,x
    stz seq_tail,x
    stz seq_length,x
    dex
    bpl @clear
    stz seq_sectors_left
    lda seq_replace
    cmp #3
    bne :+
    jsr append_open
    jcs seq_bad
:
    ldx #10
@copy:
    lda load_name,x
    sta seq_name,x
    dex
    bpl @copy
    lda load_logical_file
    sta seq_lfn
    lda load_secondary
    sta seq_secondary
    lda #$40
    sta seq_open_flag
    stz seq_error
    clc
    rts
seq_bad_suffix:
    pla
    sec
    rts

rom_gate print_finish_command, command_finish_session_rom, 12
seq_print:
    stz cmd_active
    jsr file_call_basic_file_byte
    bcs @bad
    cmp #0
    beq @bad
    sta basic_file_lfn
    cmp seq_lfn
    beq @args
    cmp fat_cmd_lfn
    bne @bad
@args:
    jsr file_call_basic_spaces
    cmp #0
    beq @items
    jsr file_call_basic_file_comma
    bcs @bad
@items:
    lda basic_file_lfn
    cmp fat_cmd_lfn
    beq @command
    lda #$40
    sta seq_emitting
    jsr file_call_basic_print
    stz seq_emitting
    bcs @bad
    lda seq_error
    cmp #1
    rts
@command:
    ; Submit only complete statements. PRINT's optional CR is data here.
    stz position_reply
    stz command_reply
    stz seq_target
    lda #$41
    sta seq_emitting
    jsr file_call_basic_print
    stz seq_emitting
    bcs @bad
    lda seq_target
    sta command_length
    jmp print_finish_command
@bad:
    sec
    rts

seq_close_body:
    stz cmd_active
    stz seq_selected
    stz seq_open_flag
    stz seq_lfn
    stz seq_publish_attempted
    lda seq_error
    jne seq_abort
    lda seq_replace
    cmp #4
    bne :+
    stz command_reply
:
    cmp #3
    bcc seq_normal_close
    bne seq_no_data
    fat_compare seq_length, ap_record+28
    bne seq_normal_close
seq_no_data:
    clc
    rts
seq_normal_close:
    lda seq_length
    ora seq_length+1
    ora seq_length+2
    ora seq_length+3
    jeq seq_bad
    ldx seq_length
    lda seq_length+1
    and #1
    bne @pad_upper
    cpx #0
    beq @publish
    lda #0
@pad_lower:
    sta seq_buffer,x
    inx
    bne @pad_lower
@pad_upper:
    lda #0
@pad:
    sta seq_buffer+$100,x
    inx
    bne @pad
    jsr seq_flush_rom
    jcs seq_abort
@publish:
    lda seq_replace
    cmp #3
    jeq append_close
    ; The caller may have changed folders while the output was open.
    ldx #3
@save_directory:
    lda fat_cwd,x
    pha
    lda seq_parent,x
    sta fat_cwd,x
    dex
    bpl @save_directory
    jsr seq_publish_file
    .repeat 4, i
        pla
        sta fat_cwd+i
    .endrepeat
    rts

seq_publish_file:
    lda seq_name
    bne @short
    jsr seq_long_close
    bcs seq_abort
    bra seq_release_old
@short:
    lda seq_replace
    sta save_replace
    ldx #10
@copy:
    lda seq_name,x
    sta load_name,x
    dex
    bpl @copy
    jsr save_directory
    jcs seq_abort
    ldx #3
@old:
    lda #0
    ldy save_replace
    beq :+
    lda fat_cluster,x
:
    sta seq_old,x
    dex
    bpl @old
    fat_copy seq_first, save_cluster_first
    fat_copy seq_length, save_publish_size
    jsr save_publish_directory
    bcs seq_abort
seq_release_old:
    fat_copy seq_old, seq_entry_cluster
    jmp seq_release_output

seq_abort:
    ; The directory might already reference this chain after an I/O error.
    lda seq_publish_attempted
    bne seq_abort_failed
    fat_copy seq_first, seq_entry_cluster
    jsr seq_release_output
seq_abort_failed:
    sec
    rts

seq_new_cluster:
    lda #1
    sta save_needed
    lda seq_tail
    ora seq_tail+1
    ora seq_tail+2
    ora seq_tail+3
    beq seq_new_initial
    fat_copy seq_tail, save_scan_cluster
    jsr save_allocate_near
    bra seq_new_allocated
seq_new_initial:
    jsr save_allocate_first
seq_new_allocated:
    jcs seq_new_done
    jsr save_commit_allocation
    jcs seq_new_done
    sec
    .repeat 4,i
        lda info_pending+i
        sbc #(i=0)
        sta info_pending+i
    .endrepeat
    lda seq_tail
    ora seq_tail+1
    ora seq_tail+2
    ora seq_tail+3
    bne seq_new_link
    fat_copy save_cluster_first, seq_first
    bra seq_new_tail
seq_new_link:
    fat_copy seq_tail, seq_entry_cluster
    fat_copy save_cluster_first, seq_entry_value
    jsr seq_write_entry
    bcs seq_new_done
seq_new_tail:
    fat_copy save_cluster_first, seq_tail
    fat_copy seq_tail, fat_cluster
    jsr file_call_fat32_cluster_lba
    fat_copy fat_work, seq_lba
    lda fat_spc
    sta seq_sectors_left
    clc
seq_new_done:
    rts

seq_emit_flush_body:
    jsr seq_flush_rom
    bcc @done
    lda seq_replace
    cmp #3
    bne @fail
    jsr seq_abort
    ldx #3
@clear:
    stz seq_first,x
    stz info_pending,x
    dex
    bpl @clear
    lda #7
    sta command_reply
@fail:
    sec
@done:
    rts

seq_flush_rom:
    lda seq_sectors_left
    bne @copy_start
    jsr seq_new_cluster
    bcs seq_flush_done
@copy_start:
    ldx #0
@copy:
    lda seq_buffer,x
    sta SD_BUFFER,x
    lda seq_buffer+$100,x
    sta SD_BUFFER+$100,x
    inx
    bne @copy
    fat_copy seq_lba, fat_work
    jsr file_call_fat_read_lba_address
    bcs seq_flush_done
    jsr file_call_sd_write_wide
    bcs seq_flush_done
    dec seq_sectors_left
    inc seq_lba
    bne seq_flush_done
    inc seq_lba+1
    bne seq_flush_done
    inc seq_lba+2
    bne seq_flush_done
    inc seq_lba+3
seq_flush_done:
    rts

.segment "CODE"
basic_dos_runtime:
    dex
    dex
    dex
    lda #11
    jmp file_overlay

.segment "DOS_CORE"
rom_gate read_dos_status, basload_status_read_rom, 12
