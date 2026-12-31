; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Entry veneers for callers that run outside BASIC ROM bank 4.
.segment "CODE"
rom_gate bank_read, bank_read_rom, 12
rom_gate bank_write, bank_write_rom, 12
rom_gate basic_bank, basic_bank_keyword_rom, 4
rom_gate basic_break_result, basic_break_result_keyword_rom, 4
rom_gate basic_char, basic_char_keyword_rom, 12
rom_gate basic_remember, basic_remember_keyword_rom, 4
rom_gate basic_stop, basic_stop_keyword_rom, 4


; Entrypoints for the former $9000 BASIC extension.
rom_gate basic_restart, basic_restart_ext_rom, 4
rom_gate basic_unsigned_byte, basic_unsigned_byte_ext_rom, 4

rom_gate basic_string_get, basic_string_get_ext_rom, 4


; Call the legacy interpreter in ROM bank 0. BASIC_EXT callers also
; need bank 0 selected for their own calls into that interpreter.
.segment "BASIC_CORE"
rom_gate keyword_call_basic_file_comma, basic_file_comma, 0
rom_gate keyword_call_console_putc, console_putc, 0
rom_gate keyword_call_editor_read_line, editor_read_line, 0
rom_gate input_parse_field, ch_parse, 8
rom_gate input_save_number, channel_store_number, 2
rom_gate keyword_call_input_store_string, input_store_string, 0
rom_gate keyword_call_keyboard_break_check, keyboard_break_check, 0
rom_gate keyword_call_keyword_argument, keyword_argument, 0
rom_gate keyword_call_math_divide, math_divide, 0
rom_gate keyword_call_math_fre, math_fre, 0
rom_gate keyword_call_math_operands, math_operands, 0
rom_gate keyword_call_math_peek, math_peek, 0
rom_gate keyword_call_math_apply_sign, math_apply_sign, 0
rom_gate keyword_call_num_enter_depth, num_enter_depth, 0
rom_gate keyword_call_num_expression, num_expression, 0
rom_gate keyword_call_num_multiply, num_multiply, 0
rom_gate keyword_call_num_negate_value, num_negate_value, 0
rom_gate keyword_call_string_descriptor, string_descriptor, 0
rom_gate keyword_call_string_load_descriptor, string_load_descriptor, 0
rom_gate keyword_call_video_bad, video_bad, 0
rom_gate keyword_call_video_byte, video_byte, 0
rom_gate keyword_call_video_comma, video_comma, 0
rom_gate keyword_call_video_end, video_end, 0
rom_gate keyword_call_video_expression, video_expression, 0
rom_gate keyword_call_wide_require_narrow, wide_require_narrow, 0
rom_gate keyword_call_wide_narrow, wide_narrow, 0

; Calls from the bank-4 extension into the bank-0 interpreter.
rom_gate extension_call_arena_alloc, arena_alloc_rom, 12
rom_gate extension_call_arena_full, arena_full_rom, 12
extension_call_basic_file_comma = keyword_call_basic_file_comma
rom_gate extension_call_basic_print_character, basic_print_character, 0
rom_gate extension_call_dim_delimiter, dim_delimiter, 0
rom_gate extension_call_directory_clrchn, directory_clrchn, 0
.segment "FAT_CORE"
rom_gate extension_call_directory_file_error, directory_file_error, 0
.segment "BASIC_CORE"
rom_gate extension_call_kernal_mouse_scan, kernal_mouse_scan, 0
extension_call_math_divide = keyword_call_math_divide
extension_call_num_enter_depth = keyword_call_num_enter_depth
extension_call_num_expression = keyword_call_num_expression
extension_call_num_negate_value = keyword_call_num_negate_value
rom_gate extension_call_num_radix, num_radix, 0
rom_gate extension_call_num_statement_value, num_statement_value, 0
.segment "BASIC_CORE"
rom_gate extension_call_rpt_match, rpt_match, 2
.segment "BASIC_CORE"
rom_gate extension_call_scalar_address, scalar_address_rom, 12
rom_gate extension_call_string_concat, string_concat, 0
extension_call_string_descriptor = keyword_call_string_descriptor
extension_call_string_load_descriptor = keyword_call_string_load_descriptor
rom_gate extension_call_string_numeric, string_numeric, 0
rom_gate extension_call_string_prepare, string_prepare, 0
rom_gate extension_call_string_repeat, string_repeat, 2
rom_gate extension_call_var_lookup, var_lookup_rom, 12
rom_gate extension_call_video_comma, video_comma, 0
rom_gate extension_call_wide_narrow, wide_narrow, 0
rom_gate extension_call_wide_negate_high, wide_negate_high, 0
rom_gate extension_call_wide_require_narrow, wide_require_narrow, 0

; Bank-local twin of basic_spaces, avoiding a bank transition per token.
bank4_basic_spaces:
    lda basic_line,x
    cmp #' '
    bne @done
    inx
    bra bank4_basic_spaces
@done:
    rts

; Callers already in ROM bank 0 can enter these gates in the same bank.
.segment "CODE"
rom_gate basic_direct_keyword, basic_direct_keyword_keyword_rom, 4
rom_gate basic_input_console, basic_input_console_keyword_rom, 4
rom_gate basic_remember_next, basic_remember_next_keyword_rom, 4
rom_gate extended_statement, extended_statement_keyword_rom, 2
rom_gate input_invalid, input_invalid_keyword_rom, 4
rom_gate joy_keyboard_event, joy_keyboard_event_keyword_rom, 4
rom_gate keyword_function, keyword_function_keyword_rom, 4
rom_gate math_abs, math_abs_keyword_rom, 4
rom_gate math_int, math_int_keyword_rom, 4
rom_gate math_match_function, math_match_function_keyword_rom, 4
rom_gate storage_function, storage_function_keyword_rom, 4
rom_gate basic_mouse_tick, basic_mouse_tick_ext_rom, 4
rom_gate basic_mouse_value, basic_mouse_value_ext_rom, 4
rom_gate directory_append, directory_append_ext_rom, 3
rom_gate directory_end_line, directory_end_line_ext_rom, 3
rom_gate kernal_clall, kernal_clall_rom, 12
rom_gate num_line_decimal, num_line_decimal_rom, 4
rom_gate read_value_variable, read_expression_variable, 4
rom_gate keyword_quantity, keyword_quantity_keyword_rom, 4
rom_gate math_multiply, math_multiply_keyword_rom, 4
rom_gate math_mwheel, math_mwheel_keyword_rom, 4
rom_gate video_layer_tile_address, video_layer_tile_address_keyword_rom, 4
rom_gate wide_divide, wide_divide_keyword_rom, 4
rom_gate wide_function, wide_function_keyword_rom, 4
rom_gate wide_negate, wide_negate_keyword_rom, 4
rom_gate basic_runtime_init, basic_runtime_init_ext_rom, 4
rom_gate basic_string_expression_check, string_check_spacing, 2
rom_gate basic_string_print, basic_string_print_ext_rom, 4
rom_gate read_mbf_gate, mb_read_data, 4
rom_gate string_arrays_clear, string_arrays_clear_ext_rom, 4
rom_gate string_condition, string_condition_ext_rom, 4
rom_gate string_format_numeric, string_format_numeric_ext_rom, 4
rom_gate string_operand, string_operand_ext_rom, 4
rom_gate wide_multiply, wide_multiply_ext_rom, 4
rom_gate basic_string_check, string_check_rom, 4
rom_gate string_reference, string_reference_ext_rom, 4
rom_gate var_reference, var_reference_ext_rom, 4
rom_gate var_write, var_write_ext_rom, 4

rom_gate poke_indexed_address, poke_indexed_address_rom, 4

.segment "CODE"
rom_gate num_packed_gate, dp_expression_from_legacy, 4
