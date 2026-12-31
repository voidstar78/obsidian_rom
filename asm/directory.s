; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"

; One generated, read-only device-8 directory channel.
; SAVE excludes readers. Borrow staging beyond the parked cursor
; for directory records, with room for five VFAT fragments.
command_file_exists_reply = 4
dir_buffer = $af80
dir_display = $af20
.assert dir_display >= parked_cursor+27, error, "Directory overlaps cursor"
.assert dir_buffer+$80 <= fn_nested_lines, error, "Directory overlaps FN"
dir_long = $b43d
dir_native = 6             ; FAT32 wildcard listing on the public directory channel.
dir_advance = $b465
dir_phase = $b463
dir_record_start = $b441
dir_load_limit = $b43e
dir_end = $b440
dir_link = $b442
dir_size = $b444
dir_remainder = $b448
dir_entry = $a1
dir_attr = $b44c
dir_count = $b44d
dir_volume_label = $b44e
dir_fat_lba = $b459
dir_free = $b45b
dir_left = $b45d
dir_status = $b45f
dir_open_file = $b460
dir_selected = $b461
dir_read = $b462
dir_volume_sectors = $b464
; Preserve the VFAT name while the FAT iterator crosses sectors.
dir_lfn_name = $b420
dir_lfn_limit = 65
.assert dir_display+dir_lfn_limit <= dir_buffer, error, "Directory name too large"
dir_lfn_left = dir_lfn_name+18
dir_lfn_checksum = dir_lfn_left+1
dir_lfn_valid = dir_lfn_left+2

directory_build:
    lda dir_open_file
    ora browse_lfn
    jne directory_channel_error
    stz dir_long
    bra directory_build_selected
directory_build_mode:
    lda dir_open_file
    ora browse_lfn
    jne directory_channel_error
directory_build_selected:
    stz dir_status
    stz dir_selected
    lda fat_enabled
    bne @fat32
    jsr sd_init
    jcs directory_device_error
    jsr disk_read_root
    jcs directory_file_error
    lda dir_volume_sectors
    jne directory_file_error
    lda dir_volume_sectors+1
    cmp #$20
    jne directory_file_error
    bra @generate
@fat32:
    jsr fat_dir_first
    jcs directory_file_error
@generate:
    stz dir_end
    stz dir_read
    stz dir_advance
    stz dir_lfn_valid
    lda #1
    sta dir_phase
    sta dir_link
    lda #8
    sta dir_link+1
    lda #1
    jsr directory_append
    lda #8
    jsr directory_append

    ; Program-style header: line number 0 and a quoted FAT volume label.
    stz num_value
    stz num_value+1
    jsr directory_begin_line
    lda #$12
    jsr directory_append
    lda #34
    jsr directory_append
    ldx #0
@label:
    lda dir_volume_label,x
    jsr directory_append
    inx
    cpx #11
    bne @label
    lda dir_long
    beq :+
    jmp directory_long_header
:
    ldx #0
@header_tail:
    lda directory_header_tail,x
    beq @header_done
    jsr directory_append
    inx
    bra @header_tail
@header_done:
    lda fat_enabled
    bne @header_ready
    stz dir_entry
    lda #>SD_BUFFER
    sta dir_entry+1
    lda #16
    sta dir_count
@header_ready:
    jmp directory_end_line

directory_refill:
    stz dir_read
    stz dir_end
    lda dir_phase
    cmp #1
    beq @files
    cmp #2
    bne @finished
    lda #3
    sta dir_phase
    lda #0
    jsr directory_append
    jsr directory_append
    clc
    rts
@finished:
    sec
    rts
@files:
    lda dir_long
    cmp #5
    bne :+
    lda dir_advance
    cmp #2
    jeq @footer
    jmp cwd_next
:
    lda dir_advance
    jne @next_entry
@entry:
    lda (dir_entry)
    jeq @footer
    cmp #$e5
    jeq @skip_name
    cmp #'.'
    bne :+
    ldx dir_long
    jeq @skip_name
:
    ldy #11
    lda (dir_entry),y
    sta dir_attr
    cmp #$0f
    jeq @long_entry
    and #8
    jne @skip_name
    jsr directory_include
    jcs @skip_name
    ldy #28
    ldx #0
@size:
    lda (dir_entry),y
    sta dir_size,x
    iny
    inx
    cpx #4
    bne @size
    lda dir_long
    cmp #1
    beq @long_size
    lda dir_attr
    and #$10
    beq @blocks
    stz num_value
    stz num_value+1
    bra @record
@blocks:
    lda dir_long
    cmp #dir_native
    bne :+
    jsr directory_native_size
    bra @record
:
    jsr directory_divide
    lda dir_remainder
    ora dir_remainder+1
    beq @file_count
    inc dir_size
    bne @file_count
    inc dir_size+1
    bne @file_count
    inc dir_size+2
@file_count:
    jsr directory_count_value
    bra @record
@long_size:
    jsr directory_long_size
@record:
    jsr directory_begin_line
    lda dir_long
    cmp #1
    beq :+
    cmp #dir_native
    bne :++
:
    jsr directory_long_prefix
:
    lda #34
    jsr directory_append
    jsr directory_lfn_emit
    bcc @close_quote
    ldy #0
@name:
    lda (dir_entry),y
    cmp #' '
    beq @extension
    jsr directory_append
    iny
    cpy #8
    bne @name
@extension:
    ldy #8
    lda (dir_entry),y
    cmp #' '
    beq @close_quote
    lda #'.'
    jsr directory_append
@extension_byte:
    lda (dir_entry),y
    cmp #' '
    beq @close_quote
    jsr directory_append
    iny
    cpy #11
    bne @extension_byte
@close_quote:
    jsr directory_match
    bcc :+
    stz dir_end
    jmp @next_entry
:
    lda #34
    jsr directory_append
    lda #' '
    jsr directory_append
    lda dir_long
    beq :+
    jsr directory_long_pad
:
    ldx #0
    lda dir_attr
    and #$10
    beq @type
    ldx #3
@type:
    ldy #3
@type_byte:
    lda directory_types,x
    jsr directory_append
    inx
    dey
    bne @type_byte
    inc dir_advance
    jsr directory_suffix
    jmp directory_end_line
@long_entry:
    jsr directory_lfn_collect
    bra @next_entry
@skip_name:
    stz dir_lfn_valid
@next_entry:
    lda fat_enabled
    bne @fat32_next
    clc
    lda dir_entry
    adc #32
    sta dir_entry
    bcc @remaining
    inc dir_entry+1
@remaining:
    dec dir_count
    jne @entry
    bra @footer
@fat32_next:
    jsr fat_dir_next
    jcc @entry
    lda fat_eoc
    jeq directory_file_error
@footer:
    lda fat_enabled
    beq @fat16_free
    lda dir_long
    cmp #1
    beq @kib26
    cmp #5
    beq @kib26
    cmp #dir_native
    bne :+
@kib26:
    jsr directory_free_kib
    bra @free_result
:
    jsr fat_directory_free
    bra @free_result
@fat16_free:
    jsr directory_free_blocks
@free_result:
    jcs directory_file_error
    jsr directory_begin_line
    ldx #0
@footer_byte:
    lda dir_long
    cmp #1
    beq @kib30
    cmp #5
    beq @kib30
    cmp #dir_native
    bne :+
@kib30:
    lda directory_kib_footer,x
    bra @footer_character
:
    lda directory_footer,x
@footer_character:
    beq @finish
    jsr directory_append
    inx
    bra @footer_byte
@finish:
    lda #2
    sta dir_phase
    jmp directory_end_line

directory_header_tail: .byte "     ",34," 00 2A",0
directory_types: .byte "PRGDIR"
directory_footer: .byte "BLOCKS FREE.",0
directory_kib_footer: .byte "KB FREE.",0

.segment "FAT_CORE"
; Count unused FAT entries for clusters 2..8127 on this supported geometry.
directory_free_blocks_rom:
    stz dir_free
    stz dir_free+1
    lda #<8126
    sta dir_left
    lda #>8126
    sta dir_left+1
    lda dir_fat_lba
    sta ZP_LBA_LOW
    lda dir_fat_lba+1
    sta ZP_LBA_HIGH
    jsr sd_read_rom
    bcs @failed
    ldx #4
    ldy #0
@entry:
    cpy #0
    bne @high
    lda SD_BUFFER+$000,x
    ora SD_BUFFER+$001,x
    bra @test
@high:
    lda SD_BUFFER+$100,x
    ora SD_BUFFER+$101,x
@test:
    bne @remaining
    inc dir_free
    bne @remaining
    inc dir_free+1
@remaining:
    lda dir_left
    bne @low
    dec dir_left+1
@low:
    dec dir_left
    lda dir_left
    ora dir_left+1
    beq @size
    inx
    inx
    bne @entry
    iny
    cpy #2
    bne @entry
    inc ZP_LBA_LOW
    bne @sector
    inc ZP_LBA_HIGH
@sector:
    jsr sd_read_rom
    bcs @failed
    ldx #0
    ldy #0
    bra @entry
@size:
    ; One cluster is 512 bytes. Report floor(free bytes / 254).
    stz dir_size
    stz dir_size+3
    asl dir_free
    rol dir_free+1
    lda dir_free
    sta dir_size+1
    lda dir_free+1
    sta dir_size+2
    jsr directory_free_divide
    jsr directory_free_count
    clc
@failed:
    rts

; Unsigned 32-bit division by 254. Quotient replaces dir_size.
.segment "DOS_CORE"
directory_divide_rom:
    stz dir_remainder
    stz dir_remainder+1
    ldx #32
@bit:
    asl dir_size
    rol dir_size+1
    rol dir_size+2
    rol dir_size+3
    rol dir_remainder
    rol dir_remainder+1
    sec
    lda dir_remainder
    sbc #254
    tay
    lda dir_remainder+1
    sbc #0
    bcc @next
    sty dir_remainder
    sta dir_remainder+1
    inc dir_size
@next:
    dex
    bne @bit
    rts

directory_count_value_rom:
    lda dir_size+2
    ora dir_size+3
    beq @normal
    lda #$ff
    sta num_value
    sta num_value+1
    rts
@normal:
    lda dir_size
    sta num_value
    lda dir_size+1
    sta num_value+1
    rts

.segment "CODE"
.segment "CODE"
.segment "FAT_CORE"
directory_begin_line_rom:
    lda dir_end
    sta dir_record_start
    lda #0
    jsr directory_append_ext_rom
    jsr directory_append_ext_rom
    lda num_value
    jsr directory_append_ext_rom
    lda num_value+1
    jmp directory_append_ext_rom

.segment "FAT_CORE"
directory_end_line_ext_rom:
    lda #0
    jsr directory_append_ext_rom
    lda dir_long
    beq @linked
    cmp #5
    beq @linked
    ldy dir_record_start
    lda #1
    sta dir_buffer,y
    sta dir_buffer+1,y
    clc
    rts
@linked:
    lda dir_end
    sec
    sbc dir_record_start
    clc
    adc dir_link
    sta dir_link
    lda dir_link+1
    adc #0
    sta dir_link+1
    bcs @overflow
    ldy dir_record_start
    lda dir_link
    sta dir_buffer,y
    lda dir_link+1
    sta dir_buffer+1,y
    clc
    rts
@overflow:
    jmp extension_call_directory_file_error

directory_append_ext_rom:
    phy
    ldy dir_end
    sta dir_buffer,y
    inc dir_end
    ply
    rts

.segment "FAT_CORE"
; Collect VFAT entries as they pass the short-entry iterator.
directory_lfn_collect_rom:
    ldy #12
    lda (dir_entry),y
    jne @reject
    ldy #26
    lda (dir_entry),y
    iny
    ora (dir_entry),y
    jne @reject
    lda (dir_entry)
    pha
    and #$a0
    jne @bad_ordinal
    pla
    pha
    and #$1f
    jeq @bad_ordinal
    cmp #21
    jcs @bad_ordinal
    tax
    pla
    and #$40
    beq @continuation
    stx dir_lfn_left
    ldy #13
    lda (dir_entry),y
    sta dir_lfn_checksum
    lda #1
    sta dir_lfn_valid
    ldy #dir_lfn_limit-1
    lda #0
@clear:
    sta dir_display,y
    dey
    bpl @clear
@continuation:
    lda dir_lfn_valid
    jeq @reject
    cpx dir_lfn_left
    bne @reject
    ldy #13
    lda (dir_entry),y
    cmp dir_lfn_checksum
    bne @reject
    dec dir_lfn_left
    cpx #6
    bcs @done
    lda directory_lfn_starts-1,x
    tax
@units:
    txa
@reduce:
    cmp #13
    bcc @low_record
    sbc #13
    bra @reduce
@low_record:
    tay
    lda directory_lfn_offsets,y
    tay
    iny
    lda (dir_entry),y
    bne @non_ascii
    dey
    lda (dir_entry),y
    beq @store
    cmp #34
    beq @replacement
    cmp #32
    bcc @replacement
    cmp #127
    bcc @ascii
    cmp #$a0
    bcc @replacement
    ; File clients pass these ISO-8859-1 bytes back to SETNAM.
    bra @store
@ascii:
    ldy dir_long
    beq :+
    cpy #5
    bne @store
:
    cmp #'a'
    bcc @store
    cmp #'z'+1
    bcs @store
    and #$df
    bra @store
@non_ascii:
    cmp #$ff
    bne @replacement
    dey
    lda (dir_entry),y
    cmp #$ff
    bne @replacement
    lda #0
    bra @store
@replacement:
    lda #'?'
@store:
    sta dir_display,x
    inx
    cpx #13
    beq @done
    cpx #26
    beq @done
    cpx #39
    beq @done
    cpx #52
    beq @done
    cpx #dir_lfn_limit
    bcc @units
@done:
    rts
@bad_ordinal:
    pla
@reject:
    stz dir_lfn_valid
    rts

directory_lfn_starts: .byte 0,13,26,39,52
directory_lfn_offsets: .byte 1,3,5,7,9,14,16,18,20,22,24,28,30

.segment "FAT_CORE"
directory_lfn_emit_rom:
    lda dir_lfn_valid
    stz dir_lfn_valid
    beq @miss
    lda dir_lfn_left
    bne @miss
    ldy #0
    tya
@checksum:
    lsr a
    bcc :+
    ora #$80
:
    clc
    adc (dir_entry),y
    iny
    cpy #11
    bne @checksum
    cmp dir_lfn_checksum
    bne @miss
    ldx #0
    lda dir_display
    beq @miss
@emit:
    jsr directory_append_ext_rom
    inx
    lda dir_long
    cmp #2
    bcs @time
    cpx #17
    bcc @next
    bne @emitted
    cmp #1
    bne @emitted
    bra @next
@time:
    cpx #dir_lfn_limit
    bcs @emitted
@next:
    lda dir_display,x
    bne @emit
@emitted:
    clc
    rts
@miss:
    sec
    rts

.segment "CODE"
directory_open:
    lda load_logical_file
    jeq @unavailable
    lda load_device
    cmp #8
    jne directory_device_error
    lda load_secondary
    cmp #15
    beq @command
    lda load_logical_file
    cmp seq_lfn
    jeq @already
    cmp browse_lfn
    jeq @already
    lda dir_open_file
    ora browse_lfn
    beq @name
    lda stream_lfn
    jeq @already
@name:
    lda load_logical_file
    cmp fat_cmd_lfn
    beq @already
    lda load_name_length
    jeq stream_open_shared
    ldy #0
    jsr load_name_byte
    cmp #'$'
    jne stream_open_shared
    lda browse_lfn
    bne @already
    jsr directory_options
    jcs stream_open_shared
@build:
    lda seq_lfn
    bne @already
    lda stream_lfn
    jne browse_open_gate
    jsr directory_build_mode
    bcs @result
    lda load_logical_file
    sta dir_open_file
    lda load_secondary
    sta position_secondary
    clc
@result:
    rts
@command:
    lda fat_cmd_lfn
    bne @already
    lda load_logical_file
    cmp seq_lfn
    beq @already
    cmp stream_lfn
    beq @already
    cmp parked_lfn
    beq @already
    cmp browse_lfn
    beq @already
    stz command_output
    stz command_length
    jsr directory_execute_command
    bcs @result
    lda load_logical_file
    sta fat_cmd_lfn
    clc
    rts
@already:
    lda #2
    sec
    rts
@unavailable:
    jmp directory_file_error

directory_execute_command:
    stz basload_status_cursor
    lda load_name_length
    beq @empty
    stz position_reply
    stz command_reply
    ldy #0
    jsr load_name_byte
    cmp #'U'
    jeq dos_sd_burst
    cmp #'P'
    beq @position
    cmp #'T'
    jeq tell_command
    cmp #'F'
    bne :+
    iny
    jsr load_name_byte
    cmp #'L'
    jeq fl_command
:
    jmp fat_cd_command
@position:
    jmp position_command
@empty:
    clc
    rts

rom_gate directory_close, directory_close_rom, 11
directory_clrchn:
    jsr command_finish
    stz seq_selected
    stz edit_write_selected
    stz dir_selected
    stz dir_status
    clc
    rts

; Keep the public gate in bank 0 and run selection beside the parked cursor.
rom_gate directory_chkin, directory_chkin_rom, 12
.segment "BANNEX"
directory_chkin_rom:
    phx
    jsr command_finish_session_rom
    plx
    cpx #0
    beq @normal
    cpx fat_cmd_lfn
    bne @normal
    stz basload_status_cursor
    stz dir_status
    bra @select
@normal:
    cpx #0
    beq @error
    cpx dir_open_file
    beq @shared
    cpx browse_lfn
    beq @switch
    cpx parked_lfn
    bne @error
    jsr stream_select_parked_rom
    bcs @error
    stz dir_status
    bra @select
@shared:
    lda browse_lfn
    beq @select
@switch:
    cpx dir_selected
    beq @select
    stz dir_status
@select:
    stx dir_selected
    clc
    rts

@error:
    lda #3
    sec
    rts

.segment "CODE"
directory_readst:
    lda dir_status
    rts

.segment "CODE"
directory_chrin:
    lda dir_selected
    jeq directory_channel_error
    cmp fat_cmd_lfn
    jeq basload_status_read
    cmp stream_lfn
    jeq stream_read
    lda dir_status
    and #$40
    bne @eof
    jsr directory_byte
    bcs @failed
    pha
    lda dir_phase
    cmp #3
    bne @data
    lda dir_read
    cmp dir_end
    bne @data
    lda #$40
    sta dir_status
@data:
    pla
    clc
    rts
@failed:
    lda #$42
    sta dir_status
    jmp directory_file_error
@eof:
    lda #$42
    sta dir_status
    lda #0
    clc
    rts

; An empty device-8 command channel reports the last disk status.
.segment "BANNEX"
basload_status_read_rom:
    phx
    ldx basload_status_cursor
    lda position_reply
    cmp #3
    jeq @fl
    cmp #2
    jeq @tell
    cmp #0
    jne @position_error
    lda command_reply
    cmp #1
    beq @dir_error
    cmp #2
    beq @syntax_error
    cmp #3
    beq @file_missing
    cmp #command_file_exists_reply
    beq @file_exists
    cmp #5
    beq @scratched
    cmp #6
    beq @none
    cmp #7
    beq @write_error
    cmp #11
    beq @protected
    cmp #8
    bcs @syntax_error
    lda basload_disk_ok,x
    cpx #basload_disk_end-basload_disk_ok-1
    bra @check_last
@protected:
    lda dn_protect,x
    cpx #dn_zero-dn_protect-1
    bra @check_last
@scratched:
    cpx #20
    bcc @none
    lda command_buffer-20,x
    cpx command_buffer+10
    bra @check_last
@none:
    lda dn_zero,x
    cpx #dn_write-dn_zero-1
    bra @check_last
@write_error:
    lda dn_write,x
    cpx #dn_end-dn_write-1
    bra @check_last
@dir_error:
    lda command_dir_error,x
    cpx #command_dir_error_end-command_dir_error-1
    bra @check_last
@file_missing:
    lda command_file_missing,x
    cpx #command_file_missing_end-command_file_missing-1
    bra @check_last
@file_exists:
    lda command_file_exists,x
    cpx #command_file_exists_end-command_file_exists-1
    bra @check_last
@syntax_error:
    cpx #1
    bne @plain
    lda command_reply
    cmp #8
    bcc @plain
    cmp #10
    bne :+
    lda #'1'
    bra @syntax_len
:
    clc
    adc #'3'-8
    bra @syntax_len
@plain:
    lda command_syntax_error,x
@syntax_len:
    cpx #command_syntax_error_end-command_syntax_error-1
    bra @check_last
@fl:
    lda fl_reply,x
    cpx fl_last
    bra @check_last
@tell:
    jsr tell_status_byte_rom
    cpx #26
    bra @check_last
@position_error:
    lda position_status,x
    cpx #position_status_end-position_status-1
@check_last:
    beq @last
    inc basload_status_cursor
    bra @done
@last:
    ldx #$40
    stx dir_status
@done:
    plx
    clc
    rts
dn_protect: .byte "26,WRITE PROTECT ON,00,00",13
dn_zero: .byte "01, FILES SCRATCHED,00,00",13
dn_write: .byte "25,WRITE ERROR,00,00",13
dn_end:
basload_disk_ok: .byte "00, OK,00,00",13
basload_disk_end:
position_status: .byte "70,NO CHANNEL,00,00",13
position_status_end:
command_dir_error: .byte "39,SUBDIRECTORY NOT FOUND,00,00",13
command_dir_error_end:
command_syntax_error: .byte "30,SYNTAX ERROR,00,00",13
command_syntax_error_end:
command_file_missing: .byte "62, FILE NOT FOUND,00,00",13
command_file_missing_end:
command_file_exists: .byte "63,FILE EXISTS,00,00",13
command_file_exists_end:

.segment "CODE"
directory_byte:
    phy
    ldy dir_read
    cpy dir_end
    bcc @byte
    phx
    lda num_value
    pha
    lda num_value+1
    pha
    lda browse_lfn
    beq :+
    jsr browse_refill_gate
    bra :++
:
    jsr directory_refill
:
    php
    pla
    tay
    pla
    sta num_value+1
    pla
    sta num_value
    tya
    pha
    plp
    plx
    bcs @error
    ldy #0
@byte:
    lda dir_buffer,y
    inc dir_read
    ply
    ora #0
    clc
    rts
@error:
    ply
    sec
    rts

directory_channel_error:
    lda #3
    sec
    rts

directory_device_error:
    lda #5
    sec
    rts

directory_file_error:
    lda #4
    sec
    rts

rom_gate cwd_next, cwd_next_rom, 8
directory_load_build:
    lda load_name_length
    cmp #1
    jeq directory_build
    jsr directory_options
    bcs @fail
    jmp directory_build_mode
@fail:
    sec
    rts
directory_load:
    lda load_operation
    jne load_unsupported
    jsr directory_load_build
    bcs @done
    jsr directory_destination
    lda prg_destination+1
    cmp #8
    jcc load_unsupported
    ; Validate the entire destination before writing any bytes.
@measure:
    jsr directory_byte
    bcs @measured
    inc prg_destination
    bne :+
    inc prg_destination+1
:
    lda prg_destination+1
    cmp #>disk_ram_limit
    jcs load_unsupported
    bra @measure
@measured:
    lda dir_phase
    cmp #3
    bne @io_error
    lda prg_destination
    sta dir_load_limit
    lda prg_destination+1
    sta dir_load_limit+1
    jsr directory_load_build
    bcs @done
    jsr directory_destination
@copy:
    lda prg_destination
    cmp dir_load_limit
    bne @write
    lda prg_destination+1
    cmp dir_load_limit+1
    beq @finished
@write:
    jsr directory_byte
    bcs @io_error
    sta (prg_destination)
    inc prg_destination
    bne @copy
    inc prg_destination+1
    bra @copy
@finished:
    jsr directory_byte
    bcc @io_error
    lda dir_phase
    cmp #3
    jne directory_file_error
    jmp load_success
@io_error:
    jmp directory_file_error
@done:
    rts

directory_destination:
    lda load_address
    sta prg_destination
    lda load_address+1
    sta prg_destination+1
    ldx load_secondary
    cpx #1
    bne :+
    lda #1
    sta prg_destination
    lda #8
    sta prg_destination+1
:
    lda #2
    cpx #2
    bne :+
    lda #0
:
    sta dir_read
    rts


.segment "DOS_CORE"
directory_long_header_rom:
    ldx #0
@byte:
    lda @tail,x
    beq @done
    jsr long_directory_append
    inx
    bra @byte
@done:
    jmp long_directory_end_line
@tail: .byte "     ",34," FAT32",0

directory_long_prefix_rom:
    lda dir_long
    cmp #dir_native
    bne @kb
    jsr directory_prefix_width
@spaces:
    beq @done
    pha
    lda #' '
    jsr long_directory_append
    pla
    dec
    bra @spaces
@done:
    rts
@kb:
    lda #'K'
    jsr long_directory_append
    lda #'B'
    jsr long_directory_append
    lda #' '
    jsr long_directory_append
    jsr long_directory_append
    jmp long_directory_append

directory_long_pad_rom:
    lda dir_end
    ldy dir_long
    cpy #1
    beq @long
    cpy #dir_native
    bne @time
    jsr directory_prefix_width
    clc
    adc #23
    cmp dir_end
    beq @done
    bcc @done
    bra @pad
@time:
    cmp #24
    bra @test
@long:
    cmp #28
@test:
    bcs @done
@pad:
    lda #' '
    jsr long_directory_append
    bra directory_long_pad_rom
@done:
    rts

; Align the block count in the stock native listing's four-column field.
directory_prefix_width:
    lda num_value+1
    cmp #>1000
    bcc :+
    bne @none
    lda num_value
    cmp #<1000
    bcs @none
    bra @one
:
    ora #0
    bne @one
    lda num_value
    cmp #100
    bcs @one
    cmp #10
    bcs @two
    lda #3
    rts
@two:
    lda #2
    rts
@one:
    lda #1
    rts
@none:
    lda #0
    rts

directory_native_size_rom:
    ; The native FAT32 stream reports ceil(bytes / 256) in the size word.
    lda dir_size
    cmp #1
    lda dir_size+1
    adc #0
    sta dir_size
    lda dir_size+2
    adc #0
    sta dir_size+1
    lda dir_size+3
    adc #0
    sta dir_size+2
    stz dir_size+3
    jmp long_directory_count

directory_long_size_rom:
    ; The binary $=L stream reports floor(bytes / 1024), even for small files.
    ldx #10
@shift:
    lsr dir_size+3
    ror dir_size+2
    ror dir_size+1
    ror dir_size
    dex
    bne @shift
    jmp long_directory_count


.segment "CODE"
rom_gate directory_options, directory_options_rom, 3
rom_gate directory_include, directory_include_rom, 2
rom_gate directory_suffix, directory_suffix_rom, 2

.segment "FAT_CORE"
rom_gate directory_name_byte, load_name_byte_rom, 12
; dir_long 0 = ordinary, 1 = long, 2 = time, 3 = time directories,
; 4 = time files. Only consume recognized device 8 selectors.
dir_pattern = $b6c0
.assert dir_pattern >= command_buffer+command_capacity, error, "Pattern overlaps command"
.assert dir_pattern+64 <= num_left_fraction, error, "Pattern overlaps numbers"
directory_options_rom:
    stz dir_pattern
    stz dir_long
    ldy #1
    cpy load_name_length
    jeq @ok
    jsr directory_name_byte
    jeq @ok
    cmp #':'
    jeq @native
    cmp #'='
    jne @miss
    lda fat_enabled
    jeq @miss
    ldy #2
    cpy load_name_length
    jcs @miss
    jsr directory_name_byte
    and #$df
    cmp #'C'
    bne :+
    lda load_name_length
    cmp #3
    jne @miss
    lda #5
    jmp @set
:
    cmp #'T'
    beq @time
    cmp #'L'
    jne @miss
    lda load_name_length
    cmp #3
    bne @miss
    lda #1
    bra @set
@native:
    lda fat_enabled
    beq @miss
    lda #dir_native
    sta dir_long
    bra @pattern
@time:
    lda #2
    sta dir_long
    lda load_name_length
    cmp #3
    beq @all
    cmp #68
    bcs @miss
    ldy #3
    jsr directory_name_byte
    cmp #':'
    bne @miss
@pattern:
    lda load_name_length
    cmp #68
    bcs @miss
    ldx #0
@copy:
    iny
    cpy load_name_length
    beq @finish
    jsr directory_name_byte
    beq @finish
    cmp #'='
    beq @filter
    jsr directory_fold
    sta dir_pattern,x
    inx
    cpx #64
    bcs @miss
    bra @copy
@finish:
    stz dir_pattern,x
    clc
    rts
@filter:
    lda dir_long
    cmp #dir_native
    beq @miss
    stz dir_pattern,x
    iny
    tya
    inc
    cmp load_name_length
    bne @miss
    jsr directory_name_byte
    and #$df
    cmp #'D'
    beq @dirs
    cmp #'P'
    bne @miss
    lda #4
    bra @set
@dirs:
    lda #3
    bra @set
@all:
    lda #2
@set:
    sta dir_long
@ok:
    clc
    rts
@miss:
    sec
    rts

.segment "DOS_CORE"
directory_include_rom:
    lda dir_long
    cmp #2
    bcc @yes
    cmp #dir_native
    beq @yes
    lda (dir_entry)
    cmp #'.'
    bne @type
    ldy #1
    lda (dir_entry),y
    cmp #' '
    beq @no
@type:
    lda dir_long
    cmp #2
    beq @yes
    ldx #3
    lda dir_attr
    and #$10
    bne :+
    inx
:
    cpx dir_long
    bne @no
@yes:
    clc
    rts
@no:
    sec
    rts
directory_suffix_rom:
    lda dir_long
    beq @end
    lda #' '
    jmp long_directory_append
@end:
    rts

; Filter the complete displayed name before committing this record.
; T listings begin with the link, size and opening quote.
.segment "CODE"
rom_gate directory_match, directory_match_rom, 3
rom_gate directory_native_size, directory_native_size_rom, 2
.segment "FAT_CORE"
directory_match_rom:
    lda dir_long
    cmp #2
    bcc @yes
    ldx #0
    lda dir_pattern
    beq @yes
    ldy #4
@quote:
    lda dir_buffer,y
    iny
    cmp #34
    bne @quote
@next:
    lda dir_pattern,x
    cmp #'*'
    beq @yes
    cpy dir_end
    beq @end
    cmp #'?'
    beq @advance
    lda dir_buffer,y
    jsr directory_fold
    cmp dir_pattern,x
    bne @no
@advance:
    inx
    iny
    bra @next
@end:
    cmp #0
    bne @no
@yes:
    clc
    rts
@no:
    sec
    rts
directory_fold:
    cmp #'a'
    bcc :+
    cmp #'z'+1
    bcs :+
    and #$df
:
    rts
