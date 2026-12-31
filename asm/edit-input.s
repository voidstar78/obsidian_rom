; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Native IRQ entry runs in fixed RAM even with an add-on ROM selected.
irq_entry = $038b
irq_vector = $0314
key_vector = $032e
kernal_charset_mode = $0372 ; Read directly by the standalone EDIT client.
edit_charset = $0258 ; Keep the mode flag below the native software stack.
mouse_enabled = native_workspace+$00
mouse_pos = native_workspace+$01
mouse_buttons = native_workspace+$05
mouse_packet = native_workspace+$06
edit_previous_mode = native_workspace+$09
mouse_bounds = native_workspace+$0a
mouse_delta = native_workspace+$0e
console_face = native_workspace+$0f
edit_previous_face = native_workspace+$10
key_activity = native_workspace+$11
key_poll_budget = native_workspace+$12

.segment "CODE"
.import __FIXED_ENTRY_LOAD__, __FIXED_ENTRY_RUN__, __FIXED_ENTRY_SIZE__
install_input:
    jsr install_bank_copier
    lda #<__FIXED_ENTRY_LOAD__
    sta save_src
    lda #>__FIXED_ENTRY_LOAD__
    sta save_src+1
    lda #<__FIXED_ENTRY_RUN__
    sta save_out
    lda #>__FIXED_ENTRY_RUN__
    sta save_out+1
    lda #8                   ; FIXED_ENTRY is stored in GRAPHICS_ROM.
    ldy #<(__FIXED_ENTRY_SIZE__-1)
    jsr copy_rom_span_ram
    jmp edit_reset_state
.segment "CODE"
edit_reset_state:
    stz mouse_pending
    stz mouse_events
    stz wheel_device
    stz wheel_pending
    stz ps2_count
    stz ps2_key
    stz ps2_extended
    stz edit_charset
    ldx #mouse_delta-mouse_enabled
@clear:
    stz mouse_enabled,x
    dex
    bpl @clear
    lda #<319
    sta mouse_bounds
    lda #>319
    sta mouse_bounds+1
    lda #239
    sta mouse_bounds+2
    rts

.segment "FIXED_ENTRY"
.assert obsidian_irq = irq_entry, lderror, "IRQ entry address changed"
obsidian_irq:
    pha
    phx
    phy
    ; A vector fetch selects KERNAL ROM without changing the bank
    ; byte. Reassert the interrupted mapping before a custom CINV
    ; handler can return directly with RTI.
    lda $01
    sta $01
    ; A hook may switch ROMs and chain with a different bank selected.
    ; Latch the original bank in fixed RAM before dispatch, without
    ; adding a byte to the public stack frame used by direct RTI hooks.
    ; IRQ is masked until the default handler stacks the saved bank.
    sta obsidian_irq_default+1
    jmp (irq_vector)
obsidian_irq_default:
    lda #0                  ; patched by obsidian_irq
    pha
    stz $01
    jmp obsidian_irq_clock
obsidian_irq_return:
    pla
    sta $01
    ply
    plx
    pla
    rti

.segment "CODE"
obsidian_irq_clock:
    lda #1
    sta $9f27
    jsr basic_clock_increment
    lda rom_far_ptr
    pha
    lda rom_far_ptr+1
    pha
    jsr ext_frame
    lda key_vector
    cmp #<edit_passthrough
    bne @native_hook
    lda key_vector+1
    cmp #>edit_passthrough
    beq @restore
@native_hook:
    jsr keyboard_irq_gate
@restore:
    pla
    sta rom_far_ptr+1
    pla
    sta rom_far_ptr
@return:
    jmp obsidian_irq_return

rom_gate keyboard_irq_gate, keyboard_irq_rom, 12

.segment "BANNEX"
rom_gate keyboard_irq_read, keyboard_read, 0
; Leave ordinary BASIC and EDIT on their foreground polling paths.
; Feed a native hook while the application waits without calling GETIN.
keyboard_irq_rom:
    lda keyboard_i2c_busy
    ora edit_charset
    bne @done
    lda $00
    pha
    stz $00
    ; The raw hook must still see make and break events when a
    ; translated character awaits GETIN. Keep the oldest character.
    jsr keyboard_irq_read
    ldx key_pending
    bne @restore
    sta key_pending
@restore:
    pla
    sta $00
@done:
    rts

.segment "FIXED_ENTRY"
; Run from fixed RAM while a different RAM or ROM bank is selected.
.setcpu "65816"
irq816_return:
    sta $01
    plb
    pld
    rep #$30
    pla
    rti
.setcpu "65SC02"
.segment "CODE"
sys_call:
    php
    lda $00
    pha
    ; The selected ROM is interpreter state in system RAM bank 0.
    ldx basic_rom_bank
    lda basic_ram_bank
    jmp sys_fixed
.segment "FIXED_ENTRY"
sys_fixed:
    sta $00
    lda basic_memory_pointer+1
    cmp #$c0
    bcc @registers
    stx $01
@registers:
    lda sys_p
    pha
    lda sys_a
    ldx sys_x
    ldy sys_y
    plp
    jsr sys_dispatch
    sta sys_a
    stx sys_x
    sty sys_y
    php
    pla
    sta sys_p
    stz $01
    jmp sys_return_rom
sys_dispatch:
    jmp (basic_memory_pointer)
    ; Both BASLOAD entry paths publish VARTAB, ARYTAB and STREND.
    .res basload_vartab-irq_entry-(*-obsidian_irq), $ea
basload_slots:
    .res 6, 0
.assert basload_slots = basload_vartab, lderror, "BASLOAD pointer slots displaced"
    ; Native tools also use these bytes for caller state.
    .res 3, 0
; The public KERNAL entry runs in bank 0. The compressed source may
; point into that bank while the decoder itself executes in bank 8.
lz_read_source:
    stz $01
    lda (lz_input)
    pha
    lda #8
    sta $01
    pla
    rts

.segment "CODE"
sys_return_rom:
    pla
    sta $00
    plp
    clc
    rts

; Reuse the bank-read trampoline rather than reserving fixed IRQ RAM.
edit_probe_bank:
    lda #<$c003
    sta save_src
    lda #>$c003
    sta save_src+1
    ldx #13
    ldy #0
    lda #save_src
    jmp bank_fetch

edit_passthrough:
    rts
edit_key_hook:
    jmp (key_vector)

kernal_getin_keyboard:
    lda edit_charset
    beq @plain
    lda #8
    sta key_poll_budget
@next:
    stz key_activity
    jsr keyboard_get
    cmp #0
    bne @done
    ldx key_activity
    beq @done
    dec key_poll_budget
    bne @next
@done:
    cmp #0
    rts
@plain:
    jsr keyboard_get
    cmp #0
    rts

edit_argument_length = native_workspace+$16
edit_argument = val_buffer+$20
edit_argument_max = 32

basic_edit:
    lda seq_lfn
    ora basic_running
    bne @invalid
    stz edit_argument_length
    jsr basic_spaces
    cmp #0
    beq @enter
    cmp #'"'
    bne @invalid
    inx
    ldy #0
@copy:
    lda basic_line,x
    beq @argument
    cmp #'"'
    beq @quoted
    cpy #edit_argument_max
    bcs @invalid
    sta edit_argument,y
    iny
    inx
    bra @copy
@quoted:
    inx
    jsr basic_spaces
    cmp #0
    bne @invalid
@argument:
    ; Like LOAD, an open filename quote can end at end of input.
    sty edit_argument_length
@enter:
    jsr edit_probe_bank
    cmp #$4c
    bne @invalid
    ; BASLOAD shares the page-two bridge. Reinstall it on EDIT entry.
    jsr install_edit_far
    jsr edit_disk_start
    jmp edit_enter
@invalid:
    sec
    rts

.segment "CODE"
rom_gate edit_launch, $c003, 13
edit_enter:
    lda console_face
    sta edit_previous_face
    lda screen_mode
    sta edit_previous_mode
    bpl :+
    lda #3
    clc
    jsr kernal_screen_mode
:
    ; The editor reads the active KERNAL character mode at entry.
    lda #$41
    sta edit_charset
    lda $00
    pha
    ; EDIT selects its own RAM bank before reading the filename.
    ; Push the bytes backwards so r0 can point to them in fixed RAM.
    ldy edit_argument_length
    sty $04
    beq @argument_ready
@push_byte:
    dey
    lda edit_argument,y
    pha
    tya
    bne @push_byte
@argument_ready:
    tsx
    inx
    stx $02
    lda #1
    sta $03
    jsr system_ram_banks
    dex
    txa
    tay
    ldx #9
    lda #1
    sta $9f26
    stz basload_vartab
    stz basload_vartab+1
    jsr edit_launch
    sei
    stz $9f26
    stz $00
    ldx edit_argument_length
    beq @restored
@drop_byte:
    pla
    dex
    bne @drop_byte
@restored:
    jsr edit_disk_finish
    jsr edit_import
    stz edit_charset
    jsr console_init
    lda edit_previous_face
    jsr console_upload_font
    lda edit_previous_mode
    clc
    jsr kernal_screen_mode
    pla
    sta $00
    clc
    rts

.segment "CODE"

; The default IRQ and foreground share the same packet consumer.
kernal_mouse_config:
    php
    sei
    cld
    sta mouse_enabled
    stz mouse_pending
    stz mouse_events
    stz ps2_count
    stz mouse_offset
    stz mouse_offset+1
    stz mouse_offset+2
    stz mouse_offset+3
    jsr mouse_resolution
    lda mouse_enabled
    beq @hide
    stz $9f25
    lda #$40
    tsb $9f29
    lda mouse_enabled
    cmp #1
    bne @custom
    jsr mouse_default_sprite
    bra @detect
@custom:
    jsr mouse_write_current
    jsr mouse_show
@detect:
    jsr wheel_detect
    plp
    rts
@hide:
    jsr mouse_position_address
    lda #6
    sta $9f20
    lda #1
    sta $9f22
    lda $9f23
    and #$f3
    sta $9f23
    ; Hiding the pointer leaves the last observed button mask intact.
    stz wheel_device
    stz wheel_pending
    plp
    rts

rom_gate mouse_resolution, mouse_resolution_rom, 8
.segment "DOS_FILES"
mouse_frac = joy_snapshot+12
mouse_pending = mouse_frac+2
mouse_events = mouse_pending+1
mouse_event_tick = mouse_events+1
mouse_event_data = mouse_event_tick+1
mouse_event_capacity = 3
.assert mouse_event_data+mouse_event_capacity <= seq_buffer, error, "mouse state overlaps sequential writes"
mouse_resolution_rom:
    txa
    beq @done
    phx
    tya
    ldx #2
    jsr @axis
    pla
    ldx #0
@axis:
    stz mouse_bounds+1,x
    asl
    rol mouse_bounds+1,x
    asl
    rol mouse_bounds+1,x
    asl
    rol mouse_bounds+1,x
    sec
    sbc #1
    bcs :+
    dec mouse_bounds+1,x
:   sta mouse_bounds,x
    lda mouse_bounds+1,x
    and #$7f
    sta mouse_bounds+1,x
    lsr
    sta mouse_pos+1,x
    lda mouse_bounds,x
    ror
    sta mouse_pos,x
    txa
    lsr
    tax
    lda #1
    sta mouse_frac,x
@done:
    rts

.segment "CODE"
mouse_default_sprite:
    stz $9f25
    stz $9f20
    lda #$30
    sta $9f21
    lda #$11
    sta $9f22
    ldy #0
@row:
    ldx #0
@column:
    ; Original two-tone pointer. Each row has one outlined span.
    txa
    cmp mouse_left,y
    bcc @clear
    beq @edge
    cmp mouse_right,y
    beq @edge
    bcs @clear
    lda #1
    bra @pixel
@edge:
    lda #16
    bra @pixel
@clear:
    lda #0
@pixel:
    sta $9f23
    inx
    cpx #16
    bne @column
    iny
    cpy #16
    bne @row
    jsr mouse_position_address
    stz $9f20
    lda #$80
    sta $9f23
    lda #$89
    sta $9f23
    jsr mouse_write_position
    lda #$0c
    sta $9f23
    lda #$50
    sta $9f23
    rts

mouse_left:  .byte 0,0,0,0,0,0,0,0,0,0,0,0,0,5,6,7
mouse_right: .byte 0,1,2,3,4,5,6,7,8,9,10,6,7,8,9,8
mouse_position_address:
    stz $9f25
    lda #2
    sta $9f20
    lda #$fc
    sta $9f21
    lda #$11
    sta $9f22
    rts

rom_gate mouse_write_position, ext_write_sprite, 8

kernal_mouse_get:
    php
    sei
    phx
    phy
    jsr kernal_mouse_scan
    ply
    plx
    lda mouse_pos
    sta $00,x
    inx
    lda mouse_pos+1
    sta $00,x
    inx
    lda mouse_pos+2
    sta $00,x
    inx
    lda mouse_pos+3
    sta $00,x
    jsr mouse_get_buttons
    ldx wheel_pending
    stz wheel_pending
    plp
    cmp #0
    rts

rom_gate kernal_mouse_scan, mouse_scan_rom, 8
rom_gate mouse_get_buttons, mouse_get_buttons_rom, 8
mouse_render:
    ; An application can call mouse_get from its IRQ handler while VERA
    ; address port 0 is in use by the interrupted foreground.
    lda $9f25
    pha
    stz $9f25
    lda $9f20
    pha
    lda $9f21
    pha
    lda $9f22
    pha
    jsr mouse_write_current
    jsr mouse_show
    pla
    sta $9f22
    pla
    sta $9f21
    pla
    sta $9f20
    pla
    sta $9f25
@done:
    rts

mouse_write_current:
    jsr mouse_position_address
    jmp mouse_write_position

mouse_show:
    lda #1
    sta $9f22
    lda $9f23
    ora #$0c
    sta $9f23
    rts

.segment "DOS_FILES"
rom_gate mouse_fetch, ps2_mouse_fetch, 12
rom_gate mouse_paint, mouse_render, 0
mouse_scan_rom:
    php
    sei
    cld
    lda mouse_enabled
    beq @done
    jsr mouse_expire_events
    lda keyboard_i2c_busy
    bne @done
    lda mouse_pending
    bne @apply
    jsr mouse_fetch
    lda mouse_pending
    beq @done
@apply:
    stz mouse_pending
    lda ps2_packet
    and #$c8
    cmp #8
    bne @done
    ldx #2
:   lda ps2_packet,x
    sta mouse_packet,x
    dex
    bpl :-
    lda mouse_buttons
    pha
    lda mouse_packet
    and #7
    sta mouse_buttons
    jsr wheel_read_packet
    jsr mouse_move_rom
    lda mouse_packet+1
    ora mouse_packet+2
    beq :+
    ; Do not apply an older click at a different pointer location.
    stz mouse_events
:
    pla
    cmp mouse_buttons
    beq @paint
    ; Preserve the ordering of short down/up edges until a reader observes
    ; them. If the queue fills, the live state still tracks every packet.
    ldx mouse_events
    cpx #mouse_event_capacity
    bcs @paint
    lda mouse_buttons
    sta mouse_event_data,x
    inc mouse_events
    lda basic_jiffy
    sta mouse_event_tick
@paint:
    jsr mouse_paint
@done:
    plp
    rts

mouse_expire_events:
    lda mouse_events
    beq @done
    ; This check also runs for empty polls in the default frame scan.
    sec
    lda basic_jiffy
    sbc mouse_event_tick
    cmp #12
    bcc @done
    stz mouse_events
@done:
    rts

mouse_get_buttons_rom:
    cld
    jsr mouse_expire_events
    ldx mouse_events
    beq @live
    dec mouse_events
    lda mouse_event_data
    pha
    lda mouse_event_data+1
    sta mouse_event_data
    lda mouse_event_data+2
    sta mouse_event_data+1
    pla
    rts
@live:
    lda mouse_buttons
    rts

; Signed nine-bit PS/2 deltas. Screen Y increases downwards.
mouse_move_rom:
    ldx #0
    lda mouse_packet
    and #$10
    jsr mouse_sign
    lda mouse_packet+1
    jsr @axis
    ldx #2
    lda mouse_packet
    and #$20
    jsr mouse_sign
    sec
    lda #0
    sbc mouse_packet+2
    tay
    lda #0
    sbc mouse_delta
    sta mouse_delta
    tya
@axis:
    tay
    ; Deltas use half pixels up to 320 wide or 240 high, independently.
    cpx #0
    bne @vertical
    lda mouse_bounds+1
    beq @half
    cmp #1
    bne @full
    lda mouse_bounds
    cmp #$40
    bcs @full
    bra @half
@vertical:
    lda mouse_bounds+3
    bne @full
    lda mouse_bounds+2
    cmp #$f0
    bcs @full
@half:
    ; Keep odd steps between packets.
    tya
    phx
    cpx #0
    beq :+
    dex
:   clc
    adc mouse_frac,x
    tay
    lda mouse_delta
    adc #0
    cmp #$80
    ror
    sta mouse_delta
    tya
    ror
    tay
    lda #0
    rol
    sta mouse_frac,x
    plx
@full:
    tya
    clc
    adc mouse_pos,x
    tay
    lda mouse_pos+1,x
    adc mouse_delta
    bmi @zero
    cmp mouse_bounds+1,x
    bcc @store
    bne @max
    tya
    cmp mouse_bounds,x
    lda mouse_bounds+1,x
    bcc @store
@max:
    ldy mouse_bounds,x
    lda mouse_bounds+1,x
    bra @store
@zero:
    lda #0
    tay
@store:
    sta mouse_pos+1,x
    tya
    sta mouse_pos,x
    rts
mouse_sign:
    beq :+
    lda #$ff
:   sta mouse_delta
    rts

.segment "CODE"
basic_mouse:
    jsr num_statement_value
    bcs @done
    lda num_value
    cmp #$ff
    beq @custom
    cmp #2
    bcs @done
    ldy num_value+1
    bne @invalid
    bra @configure
@custom:
    ldy num_value+1
    cpy #$ff
    bne @invalid
@configure:
    ldx screen_width
    ldy screen_height
    jmp basic_mouse_config_gate
@done:
    rts
@invalid:
    sec
    rts

.segment "CODE"
; R49 advances the SMC mouse buffer on individual reads of register $21.
; Public mouse calls can enter with an add-on ROM mapped.
mouse_read_byte:
    ldy #$21
mouse_read_register:
    lda #$84
    jmp system_i2c_read

.segment "MOUSE_JUMPS"
    jmp native_mouse_config
    jmp native_mouse_get
.segment "MOUSE_SCAN_JUMP"
    jmp native_mouse_scan


.segment "CODE"
rom_gate basic_mouse_config_gate, basic_mouse_config_rom, 12

.segment "BANNEX"
rom_gate basic_mouse_config_hardware, kernal_mouse_config, 0
rom_gate basic_mouse_poll_hardware, kernal_mouse_scan, 0
basic_mouse_config_rom:
    jsr basic_mouse_config_hardware
    jsr basic_mouse_poll_hardware
    clc
    rts

.segment "FAT_MOUSE"
    jmp fat_mouse_config
    jmp fat_mouse_get

.segment "FAT_CORE"
rom_gate fat_mouse_config, native_mouse_config_guard, 12
rom_gate fat_mouse_get, native_mouse_get_guard, 12

.segment "BANNEX_MOUSE"
    jmp native_mouse_config_guard
    jmp native_mouse_get_guard

.segment "DOS_MOUSE"
    jmp dos_mouse_config
    jmp dos_mouse_get

.segment "DOS_CORE"
rom_gate dos_mouse_config, native_mouse_config_guard, 12
rom_gate dos_mouse_get, native_mouse_get_guard, 12

.segment "BASIC_MOUSE"
    jmp basic_irq_mouse_config
    jmp basic_irq_mouse_get

.segment "BASIC_CORE"
rom_gate basic_irq_mouse_config, native_mouse_config_guard, 12
rom_gate basic_irq_mouse_get, native_mouse_get_guard, 12

; A chained IRQ can call mouse_get while any firmware overlay is mapped.
.macro overlay_mouse slot, body, config, get
    .segment slot
    jmp config
    jmp get
    .segment body
    rom_gate config, native_mouse_config_guard, 12
    rom_gate get, native_mouse_get_guard, 12
.endmacro
overlay_mouse "GRAPHICS_MOUSE", "DOS_FILES", graphics_mouse_config, graphics_mouse_get
overlay_mouse "AUDIO_MOUSE", "AUDIO", audio_mouse_config, audio_mouse_get
overlay_mouse "FONT_MOUSE", "FONTS", font_mouse_config, font_mouse_get
