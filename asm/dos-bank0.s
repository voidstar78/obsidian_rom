; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Each public disk entry runs its existing implementation in system RAM
; bank 0. Stack slots preserve the caller's RAM bank and all API results.
.macro dos_bank0_gate entry, guarded, invoke, target, rom, transfer, fixed_segment, front
    .ifblank fixed_segment
        .segment "CODE"
    .else
        .segment fixed_segment
    .endif
    .ifblank front
        rom_gate entry, guarded, 12
    .else
        rom_gate entry, front, 12
    .endif
    .segment "BANNEX"
    rom_gate invoke, target, rom
guarded:
    pha
    php
    phx
    tsx
    lda $00
    .if transfer
        sta disk_transfer_bank
    .endif
    pha
    stz $00
    lda $0102,x
    pha
    lda $0101,x
    pha
    lda $0103,x
    plx
    plp
    jsr invoke
    php
    pha
    phx
    tsx
    .if transfer = 2
        lda disk_transfer_bank
    .else
        lda $0104,x
    .endif
    sta $00
    lda $0101,x
    sta $0105,x
    lda $0102,x
    sta $0106,x
    lda $0103,x
    sta $0107,x
    txa
    clc
    adc #4
    tax
    txs
    plx
    pla
    plp
    rts
.endmacro

dos_bank0_gate dos_open, dos_open_guard, dos_open_call, msg_open, 3, 0
dos_bank0_gate dos_close, dos_close_guard, dos_close_call, msg_close, 3, 0
dos_bank0_gate dos_chkin, dos_chkin_guard, dos_chkin_call, msg_in, 3, 0
dos_bank0_gate dos_chkout, dos_chkout_guard, dos_chkout_call, msg_out, 3, 0
dos_bank0_gate dos_chrin, dos_chrin_guard, dos_chrin_call, edit_chrin_gate, 0, 0, , dos_chrin_cached
dos_bank0_gate dos_clrchn, dos_clrchn_guard, dos_clrchn_call, edit_clrchn_gate, 0, 0
dos_bank0_gate dos_getin, dos_getin_guard, dos_getin_call, kernal_getin, 0, 0
.segment "CODE"
rom_gate dos_readst, dos_readst_cached, 12
dos_bank0_gate dos_clall, dos_clall_guard, dos_clall_call, kernal_clall_rom, 12, 0
dos_bank0_gate dos_load, dos_load_guard, dos_load_call, verbose_load, 3, 2
dos_bank0_gate dos_save, dos_save_guard, dos_save_call, msg_save, 3, 1
dos_bank0_gate dos_mciout, bulk_guard, bulk_call, bulk_write, 3, 2
dos_bank0_gate dos_macptr, dos_macptr_guard, dos_macptr_call, stream_macptr_rom, 3, 2
dos_bank0_gate native_cint, native_cint_guard, native_cint_call, native_cint_impl, 12, 0
dos_bank0_gate native_chrout, native_chrout_guard, native_chrout_call, kernal_chrout, 0, 0
dos_bank0_gate native_screen_mode, native_screen_mode_guard, native_screen_mode_call, kernal_screen_mode, 0, 0
dos_bank0_gate native_screen, native_screen_guard, native_screen_call, kernal_screen, 0, 0
dos_bank0_gate native_plot, native_plot_guard, native_plot_call, kernal_plot, 0, 0
dos_bank0_gate native_charset, native_charset_guard, native_charset_call, kernal_screen_charset_rom, 12, 0
dos_bank0_gate native_keyboard_put, native_put_guard, native_put_call, keyboard_put_rom, 12, 0
dos_bank0_gate native_keyboard_peek, native_keyboard_peek_guard, native_keyboard_peek_call, kernal_kbdbuf_peek_rom, 12, 0
dos_bank0_gate native_keyboard_modifiers, native_keyboard_modifiers_guard, native_keyboard_modifiers_call, keyboard_modifiers_rom, 12, 0
dos_bank0_gate native_mouse_config, native_mouse_config_guard, native_mouse_config_call, kernal_mouse_config, 0, 0
dos_bank0_gate native_mouse_get, native_mouse_get_guard, native_mouse_get_call, kernal_mouse_get, 0, 0
dos_bank0_gate native_mouse_scan, native_mouse_scan_guard, native_mouse_scan_call, kernal_mouse_scan, 0, 0
dos_bank0_gate kernal_bsave, bsave_guard, bsave_invoke, msg_bsave, 3, 1
dos_bank0_gate kernal_vector_stop, stop_guard, stop_call, kernal_vector_stop_check, 0, 0

dos_bank0_gate device8_listen, device8_listen_guard, device8_listen_call, device8_listen_rom, 12, 0
dos_bank0_gate device8_second, device8_second_guard, device8_second_call, device8_second_rom, 12, 0
dos_bank0_gate device8_unlisten, device8_unlisten_guard, device8_unlisten_call, device8_unlisten_rom, 12, 0, "DEVICE8_READ_GATES"
dos_bank0_gate device8_ciout, device8_ciout_guard, device8_ciout_call, device8_ciout_rom, 12, 0, "DEVICE8_CIOUT_GATE"
dos_bank0_gate device8_talk, device8_talk_guard, device8_talk_call, device8_talk_rom, 12, 0
dos_bank0_gate device8_tksa, device8_tksa_guard, device8_tksa_call, device8_tksa_rom, 12, 0
; R49 recognizes an absolute BIT at the ACPTR entry. Route EDIT
; through guarded CHRIN, and keep ordinary bus reads guarded too.
.segment "CODE"
device8_acptr:
    bit edit_charset
    jvs dos_chrin
dos_bank0_gate device8_acptr_bus, device8_acptr_guard, device8_acptr_call, device8_acptr_rom, 12, 0
dos_bank0_gate device8_untalk, device8_untalk_guard, device8_untalk_call, device8_untalk_rom, 12, 0

.segment "BANNEX"
; The caller may keep application data in another RAM bank. The generated
; directory cursor and buffer are owned by system bank zero. Leave refills,
; EOF transitions, EDIT, console input, and file data to the full handler.
dos_chrin_cached:
    php
    pha
    lda $00
    pha
    stz $00
    bit edit_charset
    bvs @slow
    lda dir_selected
    beq @slow
    cmp dir_open_file
    bne @slow
    lda stream_lfn
    ora dir_status
    bne @slow
    lda dir_phase
    cmp #3
    beq @slow
    lda dir_read
    cmp dir_end
    bcs @slow
    phx
    tax
    lda dir_buffer,x
    inc dir_read
    tsx
    sta $0103,x              ; Replace the saved input A with the result.
    lda $0102,x
    sta $00
    plx
    pla                      ; Discard the restored RAM bank.
    pla
    plp
    ora #0
    clc
    clv
    rts
@slow:
    pla
    sta $00
    pla
    plp
    jmp dos_chrin_guard

; EDIT and console READST both read one byte of state. Keep their selection
; and result flags while avoiding a return through the bank-zero overlay.
dos_readst_cached:
    phx
    lda $00
    pha
    stz $00
    ; During an EDIT compile CHKIN can restore a parked source at EOF.
    ; Read its actual status rather than the previous file's cached byte.
    lda basload_active
    bne @stream
    bit edit_charset
    bvs @edit
@stream:
    lda dir_status
    bra @result
@edit:
    lda edit_cached_status
@result:
    tax
    pla
    sta $00
    txa
    plx
    ora #0
    rts
