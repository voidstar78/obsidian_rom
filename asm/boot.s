; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; assembly
    .setcpu "65SC02"
    .segment "CODE"

; The native KERNAL workspace starts above the BASIC runtime storage.
disk_ram_start = $0400
disk_ram_limit = $9f00
native_workspace = $b800 ; System RAM bank 0
dos_workspace = $b400
.assert dir_lfn_name >= dos_workspace, error, "DOS workspace start moved"
.assert fat_kib_cached+2 <= dos_workspace+$100, error, "DOS state exceeds system page"
variable_index_bank = 0

; A is scratch on entry and exit. Leave X and Y intact.
.macro open_variable_index
    lda $00
    pha
    .assert variable_index_bank = 0, error, "index must use system RAM"
    stz $00
.endmacro
.macro close_variable_index
    pla
    sta $00
.endmacro

reset:
    sei
    cld
    ldx #$ff
    txs
    ; Reset establishes zero-page state before the KERNAL and BASIC claim
    ; their workspaces. Native callers keep their user bytes during runtime.
@clear_zp:
    stz $00,x
    dex
    bne @clear_zp
    stz $00
    lda #$ff
    sta startup_geometry_flag

    lda #$02
    sta $9f25
    ldy #$10
    sty $9f29
    lda #$90
    sta $9f2a
    sty $9f2b
    lda #$e0
    sta $9f2c

    stz $9f25
    lda #$80
    sta $9f2a
    sta $9f2b
    lda #$02
    sta $9f2c
    lda #$01
    sta $9f29

; Install the fixed RAM entry points before handing off to a cartridge.
    stz msg_flags
    stz edit_write_selected
    jsr install_input
    jsr install_rom_bridge
    jsr init816
    jsr kernal_restor
    jsr install_edit_far
    jsr fb_install_vectors
    jsr sd_init
    php
    bcs :+
    jsr fat32_mount
:
    jsr boot_cartridge
    plp
    bcs :+
    jsr load_prg
:
    jmp basic_start

.macro rom_gate entry, target, bank
entry:
    jsr rom_bridge_ram
    .word target
    .byte bank
    rts
.endmacro

; The cartridge window replaces ROM at $C000, so probe from unbanked RAM.
; A nonmatching cartridge returns through the normal ROM bridge.
rom_gate boot_cartridge, boot_cartridge_rom, 12

.segment "BANNEX"
boot_cartridge_rom:
    ldx #cart_probe_end-cart_probe-1
@copy:
    lda cart_probe,x
    sta disk_ram_start,x
    dex
    bpl @copy
    jsr disk_ram_start
    bcs @done
    ; Use the same console, palette, keyboard and audio setup as BASIC.
    ; The cartridge takes over before the banner or any SD program runs.
    jsr cart_prepare_basic
    jsr cart_ioinit
    sei
    ; The fixed KERNAL bridge survives cartridge use of user RAM.
    ; Its return path allows a cartridge to leave via RTS.
    jsr cart_run
    sei
    sec
    jmp cart_return_basic
@done:
    rts
rom_gate cart_ioinit, kernal_ioinit, 0
rom_gate cart_prepare_basic, basic_prepare_cold, 0
rom_gate cart_run, $c004, 32
rom_gate cart_return_basic, kernal_enter_basic, 0

cart_probe:
    lda $01
    pha
    lda #32
    sta $01
    ldx #3
@match:
    lda $c000,x
    cmp disk_ram_start+(cart_signature-cart_probe),x
    bne @absent
    dex
    bpl @match
    clc
    bra @restore
@absent:
    sec
@restore:
    pla
    sta $01
    rts
cart_signature:
    .byte "CX16"
cart_probe_end:
.assert cart_probe_end-cart_probe <= $100, error, "Cartridge probe exceeds cold-start scratch page"

.segment "CODE"

.include "sd.s"
.include "loader.s"
.include "kernal-load.s"
.include "ram-transfer.s"
.include "console.s"
.include "editor.s"
.include "cursor.s"
.include "span.s"
.include "directory.s"
.include "fat32.s"
.include "file-stream.s"
.include "fat32-lba.s"
.include "keyboard.s"
.include "basic.s"
.include "basic-hooks.s"
.include "basic-records.s"
.include "resident-record.s"
.include "resident-operands.s"
.include "crunch-flow.s"
.include "basic-file.s"
.include "print.s"
.include "strings.s"
.include "string-arrays.s"
.include "data.s"

.include "numeric.s"
.include "wide.s"
.include "decimal.s"
.include "val.s"
.include "logic.s"
.include "basic-memory.s"
.include "number-format.s"
.include "arrays.s"
.include "storage.s"
.include "jsrfar.s"
.include "dos-sd-burst.s"
.include "fn-frames.s"
.include "stream-switch.s"
.include "browse.s"
.include "string-values.s"
.include "i2c-write.s"
.include "dos-bank0.s"
.include "loops.s"
.include "subroutines.s"
.include "video.s"
.include "sprites.s"
.include "input-basic.s"
.include "keywords.s"
.include "input-statement.s"
.include "basic-char.s"
.segment "BASIC_CORE"
.include "video-address.s"
.segment "CODE"
.include "system-info.s"
.include "banner.s"
.include "math.s"
.include "transcendental.s"
.include "save-entry.s"
.include "bsave.s"
.include "position.s"
.include "save.s"
.include "save-fat.s"
.include "seq-long.s"
.include "dos-names.s"
.include "dos-path.s"
.include "dos-files.s"
.include "load-basic.s"
.include "basload-host.s"
.include "basload-streams.s"
.include "ren.s"
.include "directory-console.s"
.include "list-overlay.s"
.include "list-native.s"
.include "error-overlay.s"
.include "menu-overlay.s"
.include "menu-geometry.s"
.include "menu-config.s"
.include "help-overlay.s"
.include "help-panel.s"
.include "hardware-probe.s"
.include "kernal-screen.s"
.include "lzsa2.s"
.include "kernal-edit-io.s"
.include "edit-input.s"
.include "restor.s"
.include "edit-disk.s"
.include "edit-write.s"
.include "native-sequential.s"
.include "dos-command-channel.s"
.include "graphics-mode.s"
.include "screen88.s"
.include "screen88-fx.s"
.include "basic-audio.s"
.include "background-audio.s"
.include "bitmap.s"
.include "shapes.s"
.include "screen84.s"
.include "kernal-graphics.s"
.include "framebuffer.s"
.include "basic-kernal-api.s"
.segment "CODE"

nmi_handler:
    rti

irq_handler = irq_entry

    .segment "VECTORS"
    .word nmi_handler
    .word reset
    .word irq_handler

; Linker labels for test harnesses; these directives emit no ROM bytes.
.export sd_init, sd_read, sd_write_wide, SD_LBA_EXT, SD_BUFFER, load_prg

.segment "SETUP_JUMPS"
    jmp kernal_setlfs
    jmp kernal_setnam
.segment "LOAD_JUMP"
    jmp ($0330)

; Test labels only. These exports do not add ROM bytes.
.export basic_execute, basic_line, console_putc, num_error

; Debug labels. Exports do not emit ROM bytes.
.export editor_move, screen_row, screen_column

.export editor_find_span, editor_links, editor_first, editor_count, editor_limit
.export screen_width, screen_height

.segment "READST_JUMP"
    jmp dos_readst
.segment "CHANNEL_JUMPS"
    jmp ($031a)
    jmp ($031c)
    jmp ($031e)
    jmp ($0320)
.segment "INPUT_JUMPS"
    jmp ($0322)
    jmp ($0324)
.segment "GETIN_JUMP"
    jmp ($032a)

.export fat32_cluster_lba, fat_cluster, fat_data_lba, fat_shift, ZP_LBA_LOW

.segment "MEMORY_JUMPS"
    jmp basload_memtop
    jmp basload_membot
.segment "CHAROUT_JUMP"
    jmp ($0326)
.segment "SAVE_JUMP"
    jmp ($0332)


.segment "BANK_ACCESS"
    jmp bank_fetch
    jmp bank_stash
.segment "PRIMM_ENTRY"
    jmp print_inline

.segment "CODE"
; Patch the indirect operand in a short, IRQ-protected RAM routine.
; Both windows select X so the CPU handles page crossings, including $BFFF.
bank_fetch:
    php
    sei
    pha
    lda #$b1                ; LDA (zp),Y
    bra bank_copy
bank_stash:
    php
    sei
    pha
    lda #$91                ; STA (zp),Y
bank_copy:
    phx
    pha
    ldx #bank_code_end-bank_code-1
:
    lda bank_code,x
    sta font_ram,x
    dex
    bpl :-
    pla
    sta font_ram+bank_op-bank_code
    plx
    cmp #$91
    beq @store
    pla
    sta font_ram+bank_op-bank_code+1
    bra @go
@store:
    lda $03b2
    sta font_ram+bank_op-bank_code+1
    pla
@go:
    jsr font_ram
    plp
    ora #0
    rts
bank_code:
    pha
    lda $00
    pha
    lda $01
    pha
    stx $00
    stx $01
    tsx
    lda $0103,x
bank_op:
    lda ($ff),y
    sta $0103,x
    pla
    sta $01
    pla
    sta $00
    pla
    rts
bank_code_end:
.assert font_ram+bank_code_end-bank_code <= save_copy_ram, error, "Bank access trampoline too large"

; Step the caller's return address past inline text. Preserve registers.
print_inline:
    pha
    phx
    phy
@next:
    tsx
    inc $0104,x
    bne :+
    inc $0105,x
:
    lda $0104,x
    sta rom_far_ptr
    lda $0105,x
    sta rom_far_ptr+1
    lda (rom_far_ptr)
    beq @done
    jsr $ffd2
    bra @next
@done:
    ply
    plx
    pla
    rts

.segment "SANCTUM_SIGNATURE"
    ; Bank 0 build-family identifier. Application capabilities are negotiated separately.
    .byte "SCT"

.segment "KERNAL_VERSION"
    .byte sanctum_release    ; Sanctum R50 release identifier at $FF80.

.segment "CINT_ENTRY"
    jmp native_cint

.segment "BANNEX"
native_cint_impl:
    cld
    ; Restore the console colors after programs that replace the VERA palette.
    jsr initialize_base_palette
    jsr console_init_rom
    jmp init_keyboard_rom

.segment "DECOMPRESS_JUMP"
    jmp kernal_decompress

.export kernal_decompress, console_init, keyboard_raw, keyboard_init

.export basic_execute_line, basic_clear_program, basic_line

.segment "BANNEX"
var_check_reserved_rom:
    lda var_key2
    beq @allowed
    ldy #reserved_pair_end-reserved_pairs-2
@pair:
    lda var_key2
    cmp reserved_pairs+1,y
    bne @next
    lda var_key1
    and #$3f
    clc
    adc #'A'-$20
    cmp reserved_pairs,y
    beq @reserved
@next:
    dey
    dey
    bpl @pair
@allowed:
    clc
    rts
@reserved:
    sec
    rts
reserved_pairs: .byte "FNGOIFMBMXMYONORSTTITO"
reserved_pair_end:

.segment "CODE"
; Sequential output uses a dedicated sector in system RAM bank 0.
seq_name = native_workspace+$c0
seq_lfn = native_workspace+$cb
seq_open_flag = native_workspace+$cc
seq_emitting = native_workspace+$cd
seq_error = native_workspace+$d0
seq_replace = native_workspace+$d1
seq_target = native_workspace+$d2
save_prev_attr = native_workspace+$d4
seq_selected = native_workspace+$d5

seq_length = $ac30                  ; FAT32 directory size, little endian
seq_first = $ac34
seq_tail = $ac38
seq_lba = $ac3c
seq_sectors_left = $ac40
seq_old = $ac41
seq_entry_cluster = $ac45
seq_entry_value = $ac49
seq_publish_attempted = $ac4d        ; A failed directory write can be ambiguous.
seq_successor = $ac4e
seq_buffer = $a800
.assert string_array_high+$40 <= seq_length, error, "Sequential allocation overlaps variables"
.assert seq_buffer+$200 <= save_buffer, error, "Sequential sector overlaps SAVE staging"

rom_gate seq_emit_byte, seq_emit_body, 8
.segment "DOS_FILES"
seq_emit_body:
    phx
    ldx seq_replace
    cpx #4
    bne :+
    plx
    rts
:
    pha
    lda seq_error
    bne @reject
    lda seq_length
    and seq_length+1
    and seq_length+2
    and seq_length+3
    cmp #$ff
    beq @reject
    lda seq_length+1
    ldx seq_length
    and #1
    bne @upper
    pla
    sta seq_buffer,x
    bra @count
@upper:
    pla
    sta seq_buffer+$100,x
@count:
    inc seq_length
    bne @done
    inc seq_length+1
    bne :+
    inc seq_length+2
    bne :+
    inc seq_length+3
:
    lda seq_length+1
    and #1
    bne @done
    phy
    jsr seq_flush_gate
    ply
    bcc @done
    inc seq_error
@done:
    plx
    rts
@reject:
    pla
    lda #1
    sta seq_error
    plx
    rts

rom_gate seq_flush_gate, seq_emit_flush, 2

.segment "BASIC_TOKENS"
.incbin "token-bank.bin", 0, $0400

.segment "BANNEX"
rom_gate line_seek_first_gate, basic_seek, 0
rom_gate line_seek_sample_gate, basic_seek_from_record, 0
rom_gate graphics_screen_gate, console_screen, 0
rom_gate reboot_vector_gate, reboot_vector_rom, 0
rom_gate dim_one_gate, basic_dim_one_ext_rom, 4
rom_gate input_spaces_gate, basic_spaces, 0
.segment "CODE"
rom_gate basic_dim, basic_dim_rom, 12
rom_gate basic_get_keyboard, basic_get_keyboard_rom, 4
rom_gate var_check_reserved, var_check_reserved_rom, 12
rom_gate fat_read_lba, fat_read_lba_rom, 3
rom_gate fat_read_lba_address, fat_read_lba_address_rom, 3
rom_gate fat32_mount, fat32_mount_rom, 3
rom_gate fat_valid_cluster, fat_valid_cluster_rom, 3
rom_gate fat_start, fat_start_rom, 3
rom_gate fat_advance, fat_advance_rom, 3
rom_gate fat_follow, fat_follow_rom, 3
rom_gate fat_dir_first, fat_dir_first_rom, 3
rom_gate fat_dir_next, fat_dir_next_rom, 3
rom_gate fat_find, fat_find_rom, 3
rom_gate fat_find_long, fat_find_long_rom, 3
rom_gate fat_cd_command, browse_command, 11
rom_gate fat32_banked_load, fat32_banked_load_rom, 3
.segment "FAT_CORE"
rom_gate fat_lfn_read_name, load_name_byte_rom, 12
rom_gate fat_cd_short_name, load_short_name, 0
macptr_dir_lfn = dir_open_file
rom_gate macptr_directory_read, directory_chrin, 0
.segment "CODE"
rom_gate fat32_cluster_lba, fat32_cluster_lba_rom, 3
rom_gate sd_init, sd_init_rom, 3
rom_gate sd_read, sd_read_rom, 3
rom_gate sd_read_wide, sd_read_wide_rom, 3
rom_gate sd_write_wide, sd_write_wide_rom, 3
rom_gate directory_divide, directory_divide_rom, 2
rom_gate directory_begin_line, directory_begin_line_rom, 3
rom_gate load_name_byte, load_name_byte_rom, 12
rom_gate directory_lfn_collect, directory_lfn_collect_rom, 3
rom_gate directory_lfn_emit, directory_lfn_emit_rom, 3
.segment "CODE"
rom_gate edit_write_open, edit_write_open_rom, 12
rom_gate edit_write_select, edit_write_select_rom, 12
rom_gate edit_write_close, edit_write_close_rom, 12
rom_gate stream_read, stream_read_rom, 3
.segment "CODE"
rom_gate edit_write_byte, edit_write_byte_rom, 12
rom_gate kernal_memory_fill, kernal_memory_fill_rom, 12
.segment "CODE"
rom_gate native_context_save, native_context_save_rom, 12
rom_gate native_context_restore, native_context_restore_rom, 12

.segment "BANNEX"
rom_gate edit_bank_device_error, directory_device_error, 0
rom_gate edit_bank_channel_error, directory_channel_error, 0
rom_gate edit_bank_load_short_name, edit_output_name, 3
rom_gate edit_bank_file_overlay, file_overlay, 0
rom_gate edit_bank_disk_return, edit_disk_return, 0
rom_gate edit_bank_load_cache_put, load_cache_put, 0
.segment "CODE"
rom_gate editor_decode_cell, editor_decode_cell_rom, 11
.segment "BASIC_CORE"
rom_gate string_read_time, string_read_time_rom, 12
rom_gate string_read_date, string_read_date_rom, 12
.segment "CODE"
.segment "DOS_CORE"
rom_gate long_directory_append, directory_append_ext_rom, 3
rom_gate long_directory_end_line, directory_end_line_ext_rom, 3
rom_gate long_directory_count, directory_count_value_rom, 2
.segment "CODE"
rom_gate directory_long_header, directory_long_header_rom, 2
rom_gate directory_long_prefix, directory_long_prefix_rom, 2
rom_gate directory_long_pad, directory_long_pad_rom, 2
rom_gate directory_long_size, directory_long_size_rom, 2
rom_gate fat_directory_free, fat_directory_free_rom, 3
rom_gate directory_free_kib, directory_free_kib_rom, 3
rom_gate directory_free_blocks, directory_free_blocks_rom, 3
.segment "FAT_CORE"
rom_gate directory_free_divide, directory_divide_rom, 2
rom_gate directory_free_count, directory_count_value_rom, 2
.segment "CODE"
rom_gate directory_count_value, directory_count_value_rom, 2
rom_gate keyboard_raw, keyboard_raw_rom, 12
rom_gate clock_get, clock_get_rom, 12
rom_gate entropy_get, entropy_get_rom, 11
.segment "BANNEX"
rom_gate keyboard_peek_read, keyboard_read, 0
.segment "JOYSTICK_JUMPS"
    jmp kernal_joystick_scan
    jmp kernal_joystick_get
    jmp lookup_la
    jmp lookup_sa
.segment "CODE"
rom_gate kernal_joystick_scan, joy_scan_all, 8
dos_bank0_gate kernal_joystick_get, joy_guard, joy_call, kernal_joystick_get_rom, 4, 0
.segment "CODE"
rom_gate kernal_kbdbuf_get_modifiers, keyboard_modifiers_rom, 12
rom_gate system_i2c_read, system_i2c_read_rom, 12
rom_gate runtime_slow_seek, runtime_slow_seek_rom, 12
rom_gate console_graphics, console_graphics_rom, 12
rom_gate basload_memtop, basic_memtop_rom, 12
rom_gate basic_splice, basic_splice_rom, 4
rom_gate print_mbf_gate, print_mbf_rom, 4
rom_gate system_ram_banks, system_ram_banks_rom, 12
rom_gate lz_decode_gate, lz_decode, 8
rom_gate wide_decimal_digit, wide_decimal_digit_rom, 4
rom_gate wide_negate_high, wide_negate_high_rom, 4
rom_gate wide_require_narrow, wide_require_narrow_rom, 4

.segment "BASIC_CORE"

.segment "BASIC_CORE"
wide_require_narrow_rom:
    lda #0
    bit num_value+1
    bpl :+
    dec a
:
    cmp num_wide
    bne @quantity
    lda #0
    bit num_left+1
    bpl :+
    dec a
:
    cmp num_left_wide
    bne @quantity
    clc
    rts
@quantity:
    lda #error_illegal_quantity
    sta num_error
    sec
    rts


.segment "DOS_CORE"
dos_bank_nmi:
    rti
.segment "DOS_VECTORS"
    .word dos_bank_nmi, reset, irq_entry

.segment "FAT_CORE"
fat_bank_nmi:
    rti
.segment "FAT_VECTORS"
    .word fat_bank_nmi, reset, irq_entry

.segment "BASIC_CORE"
basic_bank_nmi:
    rti
.segment "BASIC_VECTORS"
    .word basic_bank_nmi, reset, irq_entry

.include "memtop.s"
.include "audio-native.s"

.include "math-mbf.s"
.include "math-decimal.s"
.include "power.s"
.include "math-variables.s"
.include "math-control.s"
.include "user-functions.s"
.include "line-index.s"

.segment "CODE"
rom_gate bitmap_draw_gate, bitmap_basic_draw, 8

.segment "GRAPHICS_CORE"
rom_gate graphics_multiply, num_multiply, 0
graphics_nmi:
    rti

.segment "GRAPHICS_VECTORS"
    .word graphics_nmi, reset, irq_entry

.segment "DOS_CORE"
; Restore bank 2 after calls into the BASIC/KERNAL implementation.
rom_gate file_call_basic_clear_program, basic_clear_program, 0
rom_gate file_call_basic_clock_poll, basic_clock_poll, 0
rom_gate file_call_basic_existing_tail, basic_existing_tail, 0
rom_gate file_call_basic_file_byte, basic_file_byte, 0
rom_gate file_call_basic_file_comma, basic_file_comma, 0
rom_gate file_call_basic_first, basic_first, 0
rom_gate file_call_basic_first_record, basic_first_record, 0
rom_gate file_call_basic_follow_record, basic_follow_record, 0
rom_gate file_call_basic_next, basic_next, 0
rom_gate file_call_basic_read_number, basic_read_number, 0
rom_gate file_call_basic_record_body, basic_record_body, 0
.segment "DOS_TAIL"
rom_gate file_call_basic_record_view, basic_record_view, 0
.segment "DOS_CORE"
rom_gate file_call_basic_record_present, basic_record_present, 0
rom_gate file_call_basic_seek, basic_seek, 0
rom_gate file_call_basic_spaces, basic_spaces, 0
rom_gate file_call_basic_splice, basic_splice, 0
rom_gate file_call_console_end_statement, console_end_statement, 0
rom_gate file_call_console_putc, console_putc, 0
rom_gate file_call_data_reset, data_reset, 0
rom_gate file_call_directory_build, directory_build, 0
rom_gate file_call_directory_byte, directory_byte, 0
rom_gate file_call_directory_chkin, directory_chkin, 0
rom_gate file_call_directory_chrin, directory_chrin, 0
rom_gate file_call_directory_close, directory_close, 0
rom_gate file_call_directory_clrchn, directory_clrchn, 0
rom_gate file_call_directory_open, directory_open, 0
rom_gate file_call_directory_readst, directory_readst, 0
rom_gate file_call_fat32_cluster_lba, fat32_cluster_lba, 0
rom_gate file_call_fat_cd_command, fat_cd_command, 0
rom_gate file_call_dos_sd_burst, dos_sd_burst_rom, 12
rom_gate file_call_fat_dir_first, fat_dir_first, 0
rom_gate file_call_fat_dir_next, fat_dir_next, 0
rom_gate file_call_fat_find, fat_find, 0
rom_gate file_call_fat_follow, fat_follow, 0
rom_gate file_call_fat_read_lba, fat_read_lba, 0
rom_gate file_call_fat_read_lba_address, fat_read_lba_address, 0
rom_gate file_call_fat_valid_cluster, fat_valid_cluster, 0
rom_gate file_call_kernal_setlfs, kernal_setlfs, 0
rom_gate file_call_kernal_setnam, kernal_setnam, 0
rom_gate file_call_keyboard_read, keyboard_read, 0
rom_gate file_call_load_cache_get, load_cache_get, 0
rom_gate file_call_load_cache_put, load_cache_put, 0
rom_gate file_call_load_short_name, load_short_name, 0
rom_gate file_call_basic_print, basic_print_items, 0
rom_gate file_call_num_print_unsigned, num_print_unsigned, 0
rom_gate file_call_num_statement_value, num_statement_value, 0
rom_gate file_call_save_load_fat_ptr, save_load_fat_ptr, 0
rom_gate file_call_save_record_dir, save_record_dir, 0
rom_gate file_call_save_release_entry, save_release_entry, 0
rom_gate file_call_sd_write_wide, sd_write_wide, 0
rom_gate file_call_seq_emit_byte, seq_emit_body, 8
rom_gate file_call_sanctum_decimal_digit, sanctum_decimal_digit, 0
rom_gate file_call_storage_reset, storage_reset, 0
rom_gate file_call_system_ram_banks, system_ram_banks, 0
rom_gate file_call_var_reference, var_reference_ext_rom, 4
rom_gate file_call_string_check, string_check_rom, 4
rom_gate file_call_string_reference, string_reference_ext_rom, 4
rom_gate file_call_input_store_string, input_store_string, 0
rom_gate file_call_var_write, var_write_ext_rom, 4
rom_gate file_call_video_end, video_end, 0
rom_gate file_call_wide_narrow, wide_narrow, 0
file_basic_dos_word:
    .byte "DOS"
file_basic_input_word:
    .byte "INPUT#"
file_basic_ready_text:
    .byte "READY.",13,0
file_directory_error:
    .byte "?DEVICE 8 DIRECTORY UNAVAILABLE",13,0
file_fat_fsinfo_lead:
    .byte "RRaA"
file_fat_fsinfo_struct:
    .byte "rrAa"
file_num_print_high:
    .byte >10000, >1000, >100, >10, 0
file_num_print_low:
    .byte <10000, <1000, <100, <10, 1

.segment "CODE"
rom_gate files_dispatch_gate, files_dispatch, 2

.include "keyword-links.s"

.segment "CODE"
rom_gate console_control, console_control_rom, 12

.segment "BANNEX"
rom_gate control_font, console_upload_font, 0
rom_gate control_clear, console_clear_text, 0
rom_gate control_return, console_end_statement, 0

.segment "CODE"
rom_gate basic_open_filename, basic_open_filename_rom, 4
rom_gate basic_open_reader, basic_open_reader_rom, 12
rom_gate basload_status_read, basload_status_read_rom, 12


.include "console-channels.s"

.segment "CODE"
rom_gate console_upload_font, console_upload_font_rom, 12
rom_gate console_restore_interpreter_font, console_restore_interpreter_font_rom, 12
rom_gate kernal_screen_charset, kernal_screen_charset_rom, 12

.include "trig-packed.s"

.include "log-exp-packed.s"

.include "close-clock.s"

.include "graphic-console.s"

.include "extended.s"

.include "ext816.s"
.include "extlast.s"
.include "palette.s"

.include "verify.s"
.include "channel-input.s"
.include "array-shape.s"
