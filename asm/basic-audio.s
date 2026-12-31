; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; BASIC parsing stays in bank 4. Synthesizer writes and pitch tables live
; in audio ROM bank 10, and are independent of the stock instrument data.
.segment "CODE"
rom_gate basic_sound, basic_sound_rom, 4
rom_gate audio_boot_init, sound_boot, 10

.segment "BASIC_CORE"
rom_gate sound_byte, video_byte, 0
rom_gate sound_comma, video_comma, 0
rom_gate sound_number, num_statement_value, 0
rom_gate sound_end, video_end, 0
rom_gate sound_apply, sound_apply_rom, 10

sound_match = native_workspace+$3a
sound_channel = native_workspace+$3b
sound_value = native_workspace+$3c
sound_command = native_workspace+$3e
sound_mode = native_workspace+$3f

basic_sound_rom:
    lda sound_match
    cmp #statement_fmvib-statement_names
    beq @vibrato
    cmp #statement_psg-statement_names
    bcc @fm
    sbc #statement_psg-statement_names
    lsr
    ora #8
    bra @command
@fm:
    sec
    sbc #statement_fm-statement_names
    lsr
    bra @command
@vibrato:
    lda #14
@command:
    sta sound_command
    and #7
    beq @initialize
    jsr sound_byte
    bcs @invalid
    sta sound_channel
    lda sound_command
    cmp #7
    beq @pair                  ; FMPOKE takes an arbitrary register byte.
    cmp #14
    beq @pair                  ; FMVIB speed is global, not a channel.
    cmp #8
    bcs @psg
    lda sound_channel
    cmp #8
    bcs @invalid
    bra @pair
@psg:
    lda sound_channel
    cmp #16
    bcs @invalid
@pair:
    jsr sound_comma
    bcs @invalid
    jsr sound_number
    bcs @invalid
    lda num_value
    sta sound_value
    lda num_value+1
    sta sound_value+1
    jmp sound_apply
@initialize:
    jsr sound_end
    bcs @invalid
    jmp sound_apply
@invalid:
    sec
    rts

.segment "AUDIO"
sound_apply_rom:
    phx                       ; Preserve BASIC's input position.
    lda sound_command
    asl
    tax
    jsr sound_dispatch
    plx
    rts
sound_dispatch:
    jmp (sound_actions,x)

sound_actions:
    .word fm_init, fm_note, fm_frequency, fm_volume
    .word fm_pan, fm_instrument, fm_drum, fm_poke
    .word psg_init_basic, psg_note_basic, psg_frequency_basic, psg_volume_basic
    .word psg_pan_basic, psg_wave_basic, fm_vibrato

fm_control = $b7a5
.assert fm_control+8 <= save_old_chain, error, "FM shadow extends into SAVE chain"
sound_pointer = $c2
sound_pitch = math_a ; avoid overwriting concatenated play strings
sound_fraction = sound_pitch+2
sound_pan = sound_pitch+3
sound_psg_gates = fm_control+8
.assert sound_psg_gates+2 <= save_old_chain, error, "PSG state extends into SAVE chain"

sound_invalid:
    sec
    rts

sound_byte_value:
    lda sound_value+1
    bne sound_invalid
    lda sound_value
    clc
    rts

; Yamaha YM2151 LFO frequency and unsigned seven-bit depths.
fm_vibrato:
    jsr sound_byte_value
    bcs @depth_error
    bmi @depth_error
    ldx #$18
    lda sound_channel
    jsr audio_ym_write
    ldx #$19
    lda sound_value
    jsr audio_ym_write
    ora #$80
    jsr audio_ym_write
    clc
    rts
@depth_error:
    lda #error_fm_depth
    sta num_error
    sec
    rts

sound_boot:
    jsr psg_init_basic
    jmp fm_init

fm_init:
    php
    sei
    jsr play_reset
    jsr ym_clear_shadows
    stz sound_channel
    stz sound_value
    stz sound_value+1
    jsr fm_vibrato
    ldy #7
@channel:
    sty sound_channel
    stz sound_mode
    cpy #1
    bne :+
    lda #2
    sta sound_mode
:
    jsr fm_patch
    ldy sound_channel
    tya
    ora #$78
    tax
    lda #0               ; Default carrier full scale, matching V63.
    jsr audio_ym_write
    dey
    bpl @channel
    plp
    clc
    rts

fm_instrument:
    jsr sound_byte_value
    bcs sound_invalid
    cmp #163
    bcs sound_invalid
    cmp #160
    beq @sine
    cmp #5
    beq @electric
    cmp #104
    bcc @fallback
    cmp #109
    bcc @transient
    cmp #120                  ; Fret Noise
    beq @transient
    cmp #132                  ; Scratch
    beq @transient
@fallback:
    lda #1
    bra @patch
@transient:
    lda #3
    bra @patch
@electric:
    lda #2
    bra @patch
@sine:
    lda #0
@patch:
    sta sound_mode
    jmp fm_patch

; Independently programmed sine and two-operator fallback timbres.
; Algorithm 7 uses C2 as the sole audible carrier in the sine patch.
; Algorithm 4 connects M2 to C2. The other pair is muted.
fm_patch:
    jsr fm_key_off
    php
    sei
    lda $00
    pha
    stz $00
    ldy sound_channel
    jsr ym_clear_drum_layer
    pla
    sta $00
    plp
    lda fm_control,y
    bne :+
    lda #$c7
:
    and #$c0
    ldx sound_mode
    beq @sine
    ora #4
    bra @control
@sine:
    ora #7
@control:
    pha
    tya
    ora #$20
    tax
    pla
    jsr audio_ym_write
    ldy #0
    lda sound_mode
    cmp #2
    bcs @decay_register
@register:
    lda fm_patch_registers,y
    ora sound_channel
    tax
    lda fm_patch_values,y
    jsr audio_ym_write
    iny
    cpy #fm_patch_values-fm_patch_registers
    bne @register
    ldx sound_mode
    beq @done
    lda sound_channel
    ora #$68
    tax
    lda #46
    jsr audio_ym_write
@done:
    clc
    rts
@decay_register:
    lda fm_patch_registers,y
    ora sound_channel
    tax
    lda sound_mode
    cmp #3
    beq @transient_value
    lda fm_electric_values,y
    bra @write_decay
@transient_value:
    lda fm_transient_values,y
@write_decay:
    jsr audio_ym_write
    iny
    cpy #fm_patch_values-fm_patch_registers
    bne @decay_register
    clc
    rts

fm_patch_registers:
    .byte $40,$48,$50,$58,$60,$68,$70
    .byte $80,$88,$90,$98,$a0,$a8,$b0,$b8
    .byte $c0,$c8,$d0,$d8,$e0,$e8,$f0,$f8
fm_patch_values:
    .byte 1,1,1,1,127,127,127
    .byte $1f,$1f,$1f,$1f,0,0,0,0
    .byte 0,0,0,0,$0f,$0f,$0f,$0f

; Independent electric piano. A soft second harmonic supplies the attack.
; The audible carrier decays even when a program leaves the key on.
fm_electric_values:
    .byte 1,2,1,1,127,44,127
    .byte $1f,$1b,$1f,$1d,$00,$11,$00,$08
    .byte $00,$08,$00,$07,$0f,$6b,$0f,$5a

; Short, independent plucked/transient voice. Decay to silence even if
; the caller leaves the note keyed on.
fm_transient_values:
    .byte 1,2,1,1,127,32,127
    .byte $1f,$1e,$1f,$1f,$00,$1b,$00,$18
    .byte $00,$17,$00,$16,$0f,$9e,$0f,$8e

; Keep the percussion preset table in bank 11. The YM shadow driver
; and the common BASIC volume and pitch paths remain in the audio bank.
rom_gate fm_drum, fm_drum_rom, 11
.segment "LIST_UI"
rom_gate drum_byte_value, sound_byte_value, 10
rom_gate drum_fm_patch, fm_patch, 10
rom_gate drum_add_layer, fm_drum_layer, 10
rom_gate drum_link_additive, fm_link_additive, 10
rom_gate drum_ym_write, audio_ym_write, 10
rom_gate drum_play_pitch, fm_play_pitch, 10
rom_gate drum_key_off, fm_key_off, 10

fm_drum_rom:
    jsr drum_byte_value
    jcs @invalid
    cmp #0
    jeq @release
    cmp #25
    jcc @invalid
    cmp #88
    jcs @invalid
    cmp #bell_tree_drum
    jeq drum_bell_tree
    cmp #long_whistle_drum
    jeq drum_long_whistle
    cmp #jingle_bell_drum
    jeq drum_jingle_bell
    cmp #short_whistle_drum
    jeq drum_short_whistle
    cmp #electric_kick_drum
    jeq drum_electric_kick
    ; Use the existing audio pointer after fm_patch. Eight bytes per
    ; preset. Split at 32 to keep the relative offset in one byte.
    lda #3
    sta sound_mode
    jsr drum_fm_patch
    sec
    lda sound_value
    sbc #25
    cmp #32
    bcc @first
    sbc #32
    ldx #<(fm_drum_voices+32*8)
    ldy #>(fm_drum_voices+32*8)
    bra @offset
@first:
    ldx #<fm_drum_voices
    ldy #>fm_drum_voices
@offset:
    stx sound_pointer
    sty sound_pointer+1
    asl
    asl
    asl
    tay
    stz sound_mode
    lda (sound_pointer),y
    bpl @write
    jsr drum_add_layer
@write:
    ldx sound_mode
    lda fm_drum_registers,x
    ora sound_channel
    tax
    lda (sound_pointer),y
    cpx #$50
    bcs :+
    and #$7f                ; Ratio byte also flags the optional carrier.
:
    jsr drum_ym_write
    iny
    inc sound_mode
    lda sound_mode
    cmp #7
    bcc @write
    lda (sound_pointer),y
    sta sound_pitch
    stz sound_fraction
    stz sound_mode
    jmp drum_play_pitch
@release:
    jsr drum_key_off
    clc
    rts
@invalid:
    sec
    rts

bell_tree_drum = 84
electric_kick_drum = 36
short_whistle_drum = 71
long_whistle_drum = 72
jingle_bell_drum = 83

; Belltree mixes three short detuned strikes with a longer ringing tone.
drum_bell_tree:
    lda #drum_bell_pitch-drum_bell_values
    ldx #<drum_bell_values
    ldy #>drum_bell_values
    bra drum_additive_patch

; The whistle clusters three sine partials and adds a short onset.
drum_long_whistle:
    lda #drum_whistle_pitch-drum_whistle_values
    ldx #<drum_whistle_values
    ldy #>drum_whistle_values

; A counts register values. X/Y point to the values followed by a key code.
drum_additive_patch:
    pha
    phx
    phy
    stz sound_mode
    jsr drum_fm_patch
    jsr drum_link_additive
    ply
    plx
    pla
    stx sound_pointer
    sty sound_pointer+1
    sta sound_mode
    ldy #0
@write:
    lda drum_additive_registers,y
    ora sound_channel
    tax
    lda (sound_pointer),y
    jsr drum_ym_write
    iny
    cpy sound_mode
    bne @write
    lda (sound_pointer),y
    sta sound_pitch
    stz sound_fraction
    stz sound_mode
    jmp drum_play_pitch

; Two ringing partials and two fast strikes give the jingle its attack.
drum_jingle_bell:
    lda #drum_jingle_pitch-drum_jingle_values
    ldx #<drum_jingle_values
    ldy #>drum_jingle_values
    bra drum_additive_patch

; Keep the whistle's clustered partials, with a quicker fall after the peak.
drum_short_whistle:
    lda #drum_short_whistle_pitch-drum_short_whistle_values
    ldx #<drum_short_whistle_values
    ldy #>drum_short_whistle_values
    bra drum_additive_patch

; Two short fundamentals reinforce the strike. C2 carries the longer body.
drum_electric_kick:
    lda #drum_electric_kick_pitch-drum_electric_kick_values
    ldx #<drum_electric_kick_values
    ldy #>drum_electric_kick_values
    bra drum_additive_patch

drum_additive_registers:
    .byte $40,$48,$50,$58,$a0,$a8,$b0,$b8,$c0,$c8,$d0,$d8,$e0,$e8,$f0,$f8
    .byte $80,$88,$90,$98
drum_bell_values:
    .byte $01,$11,$21,$31,29,28,27,16,25,25,24,10,$8e,$8e,$8e,$8e
drum_bell_pitch: .byte $71
drum_whistle_values:
    .byte $07,$08,$09,$0a,5,5,5,27,24,24,24,25,$1e,$1e,$1e,$6e
    .byte 22,22,22,27
drum_whistle_pitch: .byte $3e
drum_jingle_values:
    .byte $07,$08,$09,$27,17,17,19,27,15,16,20,22,$2e,$2e,$8e,$8e
    .byte 31,31,30,16
drum_jingle_pitch: .byte $48
drum_short_whistle_values:
    .byte $07,$08,$09,$0a,10,10,10,27,24,24,24,25,$1e,$1e,$1e,$6e
    .byte 21,21,20,26
drum_short_whistle_pitch: .byte $3e
drum_electric_kick_values:
    .byte $01,$11,$02,$01,22,21,25,14,18,17,26,12,$5e,$5e,$8e,$5e
    .byte 31,31,31,31
drum_electric_kick_pitch: .byte $2e
.assert drum_bell_pitch-drum_bell_values = 16, error, "bell patch size"
.assert drum_electric_kick_pitch-drum_electric_kick_values = drum_bell_values-drum_additive_registers, error, "kick patch size"
.assert drum_jingle_pitch-drum_jingle_values = drum_bell_values-drum_additive_registers, error, "jingle patch size"
.assert drum_whistle_pitch-drum_whistle_values = drum_bell_values-drum_additive_registers, error, "whistle patch size"
.assert drum_short_whistle_pitch-drum_short_whistle_values = drum_bell_values-drum_additive_registers, error, "short whistle patch size"

.segment "AUDIO"
; Link the additive patch's auxiliary carriers to its current base level.
; The existing channel flag is cleared when a different patch is loaded.
fm_link_additive:
    php
    sei
    lda $00
    pha
    stz $00
    ldy sound_channel
    lda ym_channel_bit,y
    tsb ym_drum_layers
    ldx ym_base_level+$18,y
    pla
    sta $00
    txa
    plp

; A is the base TL of the primary carrier (C2). The other carriers
; follow that level when FMVOL changes mid-note.
fm_additive_levels:
    pha
    lda sound_channel
    ora #$60
    tax
    pla
    jsr audio_ym_write
    pha
    txa
    ora #8
    tax
    pla
    jsr audio_ym_write
    jmp fm_layer_level

; Give selected percussion families a brief parallel transient in C1.
; M1 stays muted. C2 retains the primary, modulated voice.
fm_drum_layer:
    php
    sei
    lda $00
    pha
    stz $00
    ldx sound_channel
    lda ym_channel_bit,x
    tsb ym_drum_layers
    lda ym_base_level+$18,x
    jsr fm_layer_level
    pla
    sta $00
    plp
    lda sound_channel
    ora #$50
    tax
    lda #$11               ; Slightly detuned fundamental.
    jsr audio_ym_write
    txa
    clc
    adc #$60
    tax
    lda #20                ; Let C2 carry the sustained body of the sound.
    jsr audio_ym_write
    txa
    clc
    adc #$20
    tax
    lda #26
    jsr audio_ym_write
    txa
    clc
    adc #$20
    tax
    lda #$4e
    jmp audio_ym_write

; A is the primary carrier's base level, before global attenuation.
fm_layer_level:
    pha
    lda sound_channel
    ora #$70
    tax
    pla
    jmp audio_ym_write

.segment "LIST_UI"
fm_drum_registers: .byte $48,$68,$a8,$c8,$b8,$d8,$f8
; Indexed by documented percussion number minus 25. Each entry defines
; an independent two-operator transient. The carrier TL and pan remain
; under FMVOL and FMPAN control. Never write the global noise switch.
; M2 ratio (bit 7 enables C1), M2 level, M2 decay, M2 DT2/tail,
; C2 decay, C2 tail, key code.
; The final optional field sets the carrier sustain level and release.
; A fast initial 6 dB drop softens the rides without changing FMVOL.
.macro ym_drum_row number, ratio, level, decay, tail, attack_decay, sustain_decay, pitch, envelope
    .assert *-fm_drum_voices = (number-25)*8, error, "drum order"
    .byte ratio, level, decay, tail, attack_decay, sustain_decay
    .ifblank envelope
        .byte $8e
    .else
        .byte envelope
    .endif
    .byte pitch
.endmacro
fm_drum_voices:
    ; Hold the roll's modulated body after the fast parallel strike.
    ym_drum_row 25, $b9,12,15,$8d,16,9,$34,$2e ; snare roll
    ym_drum_row 26, $05,24,25,$57,24,20,$49 ; snap
    ym_drum_row 27, $03,31,22,$14,20,19,$69 ; high Q
    ym_drum_row 28, $26,20,22,$95,21,19,$44 ; slap
    ym_drum_row 29, $37,10,19,$93,19,18,$48 ; scratch pull
    ym_drum_row 30, $3b,14,20,$d4,20,18,$4c ; scratch push
    ym_drum_row 31, $06,26,23,$58,23,19,$58 ; sticks
    ym_drum_row 32, $04,27,27,$17,24,21,$54 ; square click
    ym_drum_row 33, $05,29,15,$4e,11,11,$62 ; metronome bell
    ym_drum_row 34, $05,32,24,$18,24,21,$5a ; metronome click
    ym_drum_row 35, $01,28,21,$12,15,15,$14 ; acoustic kick
    ym_drum_row 36, 0,0,0,0,0,0,0,0 ; dedicated additive electric kick patch
    ym_drum_row 37, $07,30,24,$15,21,19,$42 ; side stick
    ym_drum_row 38, $bd,10,17,$90,15,10,$38,$7e ; acoustic snare
    ym_drum_row 39, $39,13,19,$d2,18,17,$46 ; clap
    ym_drum_row 40, $ab,10,18,$51,16,11,$3a,$5e ; electric snare
    ym_drum_row 41, $82,32,22,$12,15,14,$1c ; low floor tom
    ym_drum_row 42, $3d, 8,21,$d4,21,18,$58 ; closed hat
    ym_drum_row 43, $82,32,22,$12,16,12,$20,$9e ; high floor tom
    ym_drum_row 44, $39,10,19,$d3,20,18,$5a ; pedal hat
    ym_drum_row 45, $82,33,21,$12,15,14,$24 ; low tom
    ym_drum_row 46, $3b, 9,14,$ce,15,14,$58 ; open hat
    ym_drum_row 47, $82,33,21,$12,15,14,$29 ; low mid tom
    ym_drum_row 48, $82,34,20,$12,15,14,$2c ; high mid tom
    ym_drum_row 49, $3d, 7,12,$8b,13,10,$56,$4e ; crash
    ym_drum_row 50, $82,34,20,$12,15,14,$30 ; high tom
    ym_drum_row 51, $29,16,12,$8d,25,12,$55,$2e ; ride
    ym_drum_row 52, $3b, 9,13,$49,12,10,$50,$1e ; china
    ym_drum_row 53, $04,25,14,$4c,25,11,$60,$2e ; ride bell
    ym_drum_row 54, $35,15,17,$cf,17,16,$5c ; tambourine
    ym_drum_row 55, $3b,10,16,$8b,14,10,$5e,$2e ; splash
    ym_drum_row 56, $03,24,18,$4e,16,15,$49 ; cowbell
    ym_drum_row 57, $37, 8,13,$c9,12,9,$52,$3e ; second crash
    ym_drum_row 58, $38,17,15,$8c,11,12,$42,$3e ; vibraslap, longer body with a faster modulator tail
    ym_drum_row 59, $37,16,13,$cc,25,12,$59,$2e ; second ride
    ym_drum_row 60, $02,29,22,$13,18,17,$40 ; high bongo
    ym_drum_row 61, $02,28,22,$13,18,17,$39 ; low bongo
    ym_drum_row 62, $02,31,22,$14,21,18,$35 ; muted conga
    ym_drum_row 63, $02,31,22,$14,16,15,$35 ; open conga
    ym_drum_row 64, $02,30,22,$14,16,15,$2c ; low conga
    ym_drum_row 65, $05,24,18,$50,17,16,$46 ; high timbale
    ym_drum_row 66, $05,24,18,$50,17,16,$40 ; low timbale
    ym_drum_row 67, $03,25,16,$8e,16,15,$58 ; high agogo
    ym_drum_row 68, $03,25,16,$8e,16,15,$51 ; low agogo
    ym_drum_row 69, $3d,10,20,$93,20,18,$52 ; cabasa
    ym_drum_row 70, $39,17,27,$17,22,19,$63 ; maracas
    ym_drum_row 71, 0,0,0,0,0,0,0,0 ; dedicated additive short whistle patch
    ym_drum_row 72, 0,0,0,0,0,0,0,0 ; dedicated additive long whistle patch
    ym_drum_row 73, $3c,12,21,$d2,20,18,$44 ; short guiro
    ym_drum_row 74, $3c,12,15,$cf,16,15,$44 ; long guiro
    ym_drum_row 75, $02,36,24,$15,21,18,$59 ; claves
    ym_drum_row 76, $04,33,22,$16,20,17,$51 ; high woodblock
    ym_drum_row 77, $04,33,22,$16,20,17,$49 ; low woodblock
    ym_drum_row 78, $01,20,22,$52,21,19,$38 ; muted cuica
    ym_drum_row 79, $01,20,20,$50,16,15,$38 ; open cuica
    ym_drum_row 80, $07,32,20,$91,21,18,$70 ; muted triangle
    ym_drum_row 81, $07,32,14,$8c,10,8,$70,$2e ; open triangle
    ym_drum_row 82, $3d,11,20,$d3,19,17,$5d ; shaker
    ym_drum_row 83, 0,0,0,0,0,0,0,0 ; dedicated additive jingle bell patch
    ym_drum_row 84, 0,0,0,0,0,0,0,0 ; dedicated additive bell tree patch
    ym_drum_row 85, $04,28,24,$16,22,20,$4c ; castanets
    ym_drum_row 86, $02,43,27,$17,21,19,$18 ; muted surdo
    ym_drum_row 87, $02,43,27,$17,13,12,$18,$3e ; open surdo
.assert *-fm_drum_voices = 63*8, error, "drum count"

.segment "AUDIO"
fm_key_off:
    lda sound_channel
    ldx #$08
    jmp audio_ym_write

fm_note:
    stz sound_mode
    lda sound_value+1
    beq @positive
    cmp #$ff
    jne sound_invalid
    lda sound_value
    beq @invalid
    eor #$ff
    inc a
    inc sound_mode
    bra @decode
@positive:
    lda sound_value
@decode:
    cmp #$80
    bcs @invalid
    pha
    and #15
    beq @release
    cmp #13
    bcs @noop
    tay
    pla
    and #$70
    cpy #1
    bne @kc
    cmp #$10
    bcc @lowest
    sbc #$10
@kc:
    ora fm_note_codes-1,y
    bra @play
@lowest:
    lda #0
@play:
    sta sound_pitch
    stz sound_fraction
    jmp fm_play_pitch
@release:
    pla
    jsr fm_key_off
    clc
    rts
@noop:
    pla
    clc
    rts
@invalid:
    sec
    rts
fm_note_codes: .byte $e,0,1,2,4,5,6,8,9,$a,$c,$d

fm_frequency:
    lda sound_value
    ora sound_value+1
    bne @check
    jsr fm_key_off
    clc
    rts
@check:
    lda sound_value+1
    cmp #>4435
    bcc @minimum
    jne sound_invalid
    lda sound_value
    cmp #<4435
    jcs sound_invalid
@minimum:
    lda sound_value
    sec
    sbc #17
    sta sound_pointer
    lda sound_value+1
    sbc #0
    jcc sound_invalid
    asl sound_pointer
    rol a
    tax
    clc
    lda sound_pointer
    adc #<sound_fm_pitch
    sta sound_pointer
    txa
    adc #>sound_fm_pitch
    sta sound_pointer+1
    ldy #0
    lda (sound_pointer),y
    sta sound_pitch
    iny
    lda (sound_pointer),y
    sta sound_fraction
    stz sound_mode
fm_play_pitch:
    lda sound_channel
    ora #$28
    tax
    lda sound_pitch
    jsr audio_ym_write
    lda sound_channel
    ora #$30
    tax
    lda sound_fraction
    jsr audio_ym_write
    lda sound_mode
    bne @done
    jsr fm_key_off
    lda sound_channel
    ora #$78
    jsr audio_ym_write          ; X is still $08.
@done:
    clc
    rts

fm_volume:
    jsr sound_byte_value
    jcs sound_invalid
    cmp #64
    jcs sound_invalid
    tay
    lda sound_channel
    ora #$78
    tax
    tya
    beq @mute
    eor #63              ; one YM total-level step per volume unit
    bra @write
@mute:
    lda #127
@write:
    jsr audio_ym_write
    ldy sound_channel
    pha
    php
    sei
    ldx $00
    stz $00
    lda ym_channel_bit,y
    and ym_drum_layers
    beq @layer_count
    lda fm_control,y
    and #7
@layer_count:
    stx $00
    tay
    plp
    pla
    cpy #7
    beq @additive
    cpy #0
    beq @done
    jsr fm_layer_level
@done:
    clc
    rts
@additive:
    jsr fm_additive_levels
    bra @done

sound_get_pan:
    jsr sound_byte_value
    bcs @invalid
    cmp #1
    bcc @invalid
    cmp #4
    bcs @invalid
    .repeat 6
        asl
    .endrepeat
    clc
    rts
@invalid:
    sec
    rts

fm_pan:
    jsr sound_get_pan
    jcs sound_invalid
    sta sound_pan
    ldy sound_channel
    lda fm_control,y
    bne :+
    lda #7
:
    and #$3f
    ora sound_pan
    pha
    tya
    ora #$20
    tax
    pla
    jsr audio_ym_write
    clc
    rts

fm_poke:
    jsr sound_byte_value
    jcs sound_invalid
    ldx sound_channel
    jsr audio_ym_write
    clc
    rts

psg_init_basic:
    jsr play_reset
    jsr audio_initialize
    stz sound_psg_gates
    stz sound_psg_gates+1
    lda #15
    sta sound_channel
@voice:
    ldy sound_channel
    lda #$ff
    sta audio_raw,y
    ldx #3
    lda #63
    jsr psg_put
    dec sound_channel
    bpl @voice
    clc
    rts

psg_note_basic:
    jsr sound_byte_value
    jcs sound_invalid
    cmp #$80
    jcs sound_invalid
    pha
    and #15
    cmp #13
    bcs @noop
    pla
    asl
    tay
    lda sound_psg_notes,y
    sta sound_pitch
    lda sound_psg_notes+1,y
    sta sound_pitch+1
    bra psg_play_pitch
@noop:
    pla
    clc
    rts

psg_frequency_basic:
    ldx sound_value+1
    cpx #>24320
    jcs sound_invalid
    ldy sound_value
    clc
    lda sound_psg_high_frac,x
    adc sound_psg_low_frac,y
    sta sound_fraction
    lda sound_psg_high_lo,x
    adc sound_psg_low_lo,y
    sta sound_pitch
    lda sound_psg_high_hi,x
    adc sound_psg_low_hi,y
    sta sound_pitch+1
    bit sound_fraction
    bpl psg_play_pitch
    inc sound_pitch
    bne psg_play_pitch
    inc sound_pitch+1
psg_play_pitch:
    jsr psg_gate_index
    lda sound_pitch
    ora sound_pitch+1
    beq @off
    lda sound_psg_gates,y
    ora psg_gate_masks,x
    bra @gate
@off:
    lda psg_gate_masks,x
    eor #$ff
    and sound_psg_gates,y
@gate:
    sta sound_psg_gates,y
    ldx #0
    lda sound_pitch
    jsr psg_put
    ldx #1
    lda sound_pitch+1
    jsr psg_put
    jmp psg_apply_mix

psg_gate_index:
    ldx sound_channel
    ldy #0
    cpx #8
    bcc @done
    iny
@done:
    rts
psg_gate_masks: .byte 1,2,4,8,16,32,64,128,1,2,4,8,16,32,64,128

psg_volume_basic:
    jsr sound_byte_value
    jcs sound_invalid
    cmp #64
    jcs sound_invalid
    sta sound_pan
    ldy sound_channel
    lda audio_raw,y
    and #$c0
    ora sound_pan
    bra psg_mix

psg_pan_basic:
    jsr sound_get_pan
    jcs sound_invalid
    sta sound_pan
    ldy sound_channel
    lda audio_raw,y
    and #$3f
    ora sound_pan
psg_mix:
    sta audio_raw,y
psg_apply_mix:
    jsr psg_gate_index
    lda sound_psg_gates,y
    and psg_gate_masks,x
    beq @muted
    lda audio_raw,x
    bra @write
@muted:
    lda #0
@write:
    ldx #2
    jsr psg_put
    clc
    rts

psg_wave_basic:
    jsr sound_byte_value
    jcs sound_invalid
    ldx #3
    jsr psg_put
    clc
    rts

; Preserve VERA port zero and the port selection across every write.
psg_put:
    php
    sei
    pha
    txa
    pha
    lda $9f25
    pha
    stz $9f25
    lda $9f20
    pha
    lda $9f21
    pha
    lda $9f22
    pha
    lda #$f9
    sta $9f21
    lda #1
    sta $9f22
    tsx
    lda sound_channel
    asl
    asl
    ora $0105,x
    adc #$c0                 ; ASL of a voice 0–15 leaves carry clear.
    sta $9f20
    lda $0106,x
    ldy $0105,x              ; Register 2 applies the shared attenuation.
    cpy #2
    bne @store
    and #$c0
    sta audio_value
    lda $0106,x
    and #$3f
    ldy sound_channel
    sec
    sbc audio_atten,y
    bcs :+
    lda #0
:
    ora audio_value
@store:
    sta $9f23
    pla
    sta $9f22
    pla
    sta $9f21
    pla
    sta $9f20
    pla
    sta $9f25
    pla
    pla
    plp
    rts

.include "sound-tables.inc"

; Both engines share the chord octave. Keep input separate from the
; statement scratch used by fm_note and psg_note_basic.
.segment "DIRECT_EXTRA"
rom_gate basic_chord, chord_statement, 10
.segment "AUDIO"
rom_gate chord_byte, video_byte, 0
rom_gate chord_comma, video_comma, 0
rom_gate chord_expression, string_save_operand, 4
rom_gate chord_concat, string_concat, 0
rom_gate chord_end, video_end, 0
rom_gate chord_spaces, basic_spaces, 0
rom_gate chord_audiobank, audiobank_rom, 11
rom_gate bg_copy, bg_copy_rom, 11
rom_gate bg_event, bg_event_rom, 11
rom_gate bg_publish, bg_publish_rom, 11
chord_octave = native_workspace+$f5
chord_mask = chord_octave+1
chord_index = chord_octave+2
.assert chord_octave > ren_old_length, error, "chord overlaps REN"
.assert chord_index < native_level, error, "chord overlaps FM levels"
chord_statement:
    lda sound_match
    cmp #statement_a-statement_names
    jeq chord_audiobank
    lda #7
    ldy sound_match
    cpy #statement_psgchord-statement_names
    bcc :+
    lda #15
:
    sta chord_mask
    lda #0
    cpy #statement_fmplay-statement_names
    beq :+
    cpy #statement_psgplay-statement_names
    bne :++
:
    inc
:
    pha
    jsr chord_byte
    bcs @error
    cmp chord_mask
    beq :+
    bcs @error
:
    sta sound_channel
    jsr chord_comma
    bcs @error
    stz num_depth
    jsr chord_expression
    bcs @error
    jsr chord_concat
    bcs @error
    jsr chord_end
    bcs @async
    pla
    sta play_sequence
    phx
    jsr chord_parse
    plx
    bcc :+
    jsr play_continue
    jmp play_break
:
    rts
@error:
    pla
    sec
    rts
@async:
    pla
    beq @invalid                 ; CHORD keeps its two-argument grammar.
    jmp chord_background
@invalid:
    sec
    rts

chord_background:
    lda sound_channel
    ldy chord_mask
    cpy #7
    beq :+
    ora #$80
:
    sta bg_channel
    jsr bg_copy
    bcs @invalid
    jsr chord_comma
    bcs @invalid
    jsr chord_byte
    bcs @invalid
    cmp #1
    bcc @invalid
    cmp #3
    bcs @invalid
    sta bg_mode
    lda #1
    sta bg_rounds
    jsr chord_spaces
    cmp #0
    beq @ready
    jsr chord_comma
    bcs @invalid
    jsr chord_byte
    bcs @invalid
    sta bg_rounds
    jsr chord_end
    bcs @invalid
@ready:
    lda bg_length
    beq @empty
    lda #<bg_text
    sta string_source
    lda #>bg_text
    sta string_source+1
    lda bg_bank
    sta string_source_bank
    lda bg_length
    sta string_first_length
    phx
    jsr bg_compile
    plx
    bcs @invalid
    lda bg_used
    beq @invalid
    jmp bg_publish
@empty:
    lda bg_mode
    cmp #1
    bne @invalid
    jmp bg_publish
@invalid:
    sec
    rts

bg_compile:
    lda chord_octave
    pha
    ldy #3
@save:
    lda play_tempo,y
    pha
    dey
    bpl @save
    jsr play_reset
    lda #2
    sta play_sequence
    jsr chord_parse
    php
    pla
    tax
    ldy #0
@restore:
    pla
    sta play_tempo,y
    iny
    cpy #4
    bcc @restore
    pla
    sta chord_octave
    phx
    plp
    rts

chord_peek:
    ldy chord_index
    cpy string_first_length
    bcs @end
    lda $00
    pha
    lda string_source_bank
    sta $00
    lda (string_source),y
    tay
    pla
    sta $00
    tya
    clc
@end:
    rts
; Persistent player settings follow the line-index cache in system bank 0.
play_tempo = $bcfa
play_default = play_tempo+1
play_dots = play_tempo+2
play_space = play_tempo+3
play_voice = play_tempo+4
.assert play_tempo > run_sequential, error, "play settings overlap index"
.assert play_voice < basic_line, error, "play settings overlap input"
; Numeric work is idle once the string and channel have been evaluated.
play_sequence = math_a+4
play_stopped = math_a+5
play_token = math_a+6
play_number = math_a+7
play_length = math_a+8
play_extra = math_a+9
play_frames = math_a+10
play_half = math_a+12
play_gap = math_a+14
play_held = math_a+16
play_force = math_a+17
play_address = math_a+19
play_pitch = math_a+21
play_divisor = math_a+22
play_tick = math_a+23
rom_gate play_clock, basic_clock_poll, 0
rom_gate play_stop, keyboard_break_check, 0
rom_gate play_continue, basic_remember_next, 0
rom_gate play_break, basic_break_result, 0

play_reset:
    lda #$40
    sta chord_octave
    lda #120
    sta play_tempo
    lda #4
    sta play_default
    lda #1
    sta play_space
    stz play_dots
    stz play_voice
    rts

; Decimal modifiers consume digits only, saturating at 255.
play_digits:
    stz play_number
@digit:
    jsr chord_peek
    bcs @done
    sec
    sbc #'0'
    cmp #10
    bcs @done
    inc chord_index
    tax
    lda play_number
    cmp #26
    bcs @max
    asl
    sta play_divisor
    asl
    asl
    clc
    adc play_divisor
    sta play_number
    txa
    adc play_number
    bcc @save
@max:
    lda #255
@save:
    sta play_number
    bra @digit
@done:
    lda play_number
    rts

play_read_length:
    jsr play_digits
    bne :+
    lda play_default
    sta play_length
    lda play_dots
    sta play_extra
    bra @dots
:
    sta play_length
    stz play_extra
@dots:
    jsr chord_peek
    bcs @done
    cmp #'.'
    bne @done
    inc chord_index
    inc play_extra
    bra @dots
@done:
    rts

; Divide the whole-note frame budget by BPM, then by denominator.
play_divide:
    sta play_divisor
    lda #0
    ldx #16
@bit:
    asl play_frames
    rol play_frames+1
    rol
    bcs @subtract
    cmp play_divisor
    bcc :+
@subtract:
    sbc play_divisor
    inc play_frames
:
    dex
    bne @bit
    rts

play_duration:
    lda #<14400
    sta play_frames
    lda #>14400
    sta play_frames+1
    lda play_tempo
    jsr play_divide
    lda play_length
    jsr play_divide
    lda play_frames
    sta play_half
    lda play_frames+1
    sta play_half+1
    ldx play_extra
    beq @spacing
@dot:
    lsr play_half+1
    ror play_half
    clc
    lda play_frames
    adc play_half
    sta play_frames
    lda play_frames+1
    adc play_half+1
    sta play_frames+1
    dex
    bne @dot
@spacing:
    stz play_gap
    stz play_gap+1
    lda play_pitch
    beq @done
    ldx play_space
    beq @done
    ; Accumulate the fraction without overflowing a 16-bit product.
    lda #0
    sta play_half
    lda play_frames
    sta play_half+1
    lda play_frames+1
    sta play_divisor
    .repeat 3
        lsr play_divisor
        ror play_half+1
        ror play_half
    .endrepeat
    lda #0
@part:
    clc
    adc play_half
    pha
    lda play_gap
    adc play_half+1
    sta play_gap
    lda play_gap+1
    adc play_divisor
    sta play_gap+1
    pla
    dex
    bne @part
    ; Round the sounding part down, keeping the total length unchanged.
    cmp #0
    beq :+
    inc play_gap
    bne :+
    inc play_gap+1
:
    sec
    lda play_frames
    sbc play_gap
    sta play_frames
    lda play_frames+1
    sbc play_gap+1
    sta play_frames+1
@done:
    rts

; The BASIC console polls VSYNC. Native callers may have the IRQ clock
; enabled, so use the jiffy byte when the system is servicing interrupts.
play_wait:
    lda play_frames
    ora play_frames+1
    beq @done
@tick:
    lda $9f26
    and #1
    beq @poll
    lda basic_jiffy
    cmp play_tick
    bne @frame
    lda $9f27
    and #1
    beq @tick
    php
    pla
    and #4
    beq @tick
    lda #1
    sta $9f27
    bra @frame
@poll:
    jsr play_clock
    bcc @tick
@frame:
    lda basic_jiffy
    sta play_tick
    jsr play_stop
    bcs @stop
    lda play_frames
    bne :+
    dec play_frames+1
:
    dec play_frames
    lda play_frames
    ora play_frames+1
    bne @tick
@done:
    clc
    rts
@stop:
    inc play_stopped
    sec
    rts

play_emit:
    lda chord_mask
    cmp #7
    bne @psg
    jmp fm_note
@psg:
    jmp psg_note_basic

play_release:
    stz sound_value
    stz play_held
    jmp play_emit

play_event:
    sta play_pitch
    jsr play_read_length
    lda play_pitch
    sta sound_value
    lda play_sequence
    cmp #2
    jeq play_record
    cmp #1
    beq @single
    jsr play_emit
    bcs @return
    inc sound_channel
    lda sound_channel
    and chord_mask
    sta sound_channel
    clc
@return:
    rts
@single:
    jsr play_duration
    lda play_pitch
    beq @rest
    lda play_held
    beq @attack
    lda play_force
    bne @attack
    lda chord_mask
    cmp #7
    bne @attack
    sec
    lda #0
    sbc play_pitch
    sta sound_value
    lda #$ff
    sta sound_value+1
@attack:
    stz play_force
    jsr play_emit
    stz sound_value+1
    bcs @return
    lda #1
    sta play_held
    bra @delay
@rest:
    jsr play_release
@delay:
    jsr play_wait
    bcs @return
    lda play_space
    beq @return
    jsr play_release
    lda play_gap
    sta play_frames
    lda play_gap+1
    sta play_frames+1
    jmp play_wait

play_record:
    jsr play_duration
    lda play_pitch
    jsr bg_event
    bcs @error
    lda play_gap
    ora play_gap+1
    beq @done
    lda play_gap
    sta play_frames
    lda play_gap+1
    sta play_frames+1
    lda #0
    jsr bg_event
    bcs @error
@done:
    clc
    rts
@error:
    inc play_stopped
    sec
    rts

chord_parse:
    stz chord_index
    stz sound_value+1
    stz play_stopped
    stz play_force
    stz play_held
    lda play_tempo
    bne :+
    jsr play_reset
:
    jsr play_clock
    lda basic_jiffy
    sta play_tick
@next:
    jsr chord_peek
    jcs @done
    inc chord_index
    cmp #'>'
    bne :+
    lda chord_octave
    cmp #$70
    beq @next
    clc
    adc #16
    bra @octave
:
    cmp #'<'
    bne :+
    lda chord_octave
    beq @next
    sec
    sbc #16
    bra @octave
:
    and #$df
    sta play_token
    cmp #'O'
    bne @length
    jsr play_digits
    cmp #8
    bcs @next
    asl
    asl
    asl
    asl
@octave:
    sta chord_octave
    bra @next
@length:
    cmp #'L'
    bne @tempo
    jsr play_read_length
    lda play_length
    sta play_default
    lda play_extra
    sta play_dots
    bra @next
@tempo:
    cmp #'T'
    bne @space
    jsr play_digits
    beq @next
    sta play_tempo
    bra @next
@space:
    cmp #'S'
    bne @trigger
    jsr play_digits
    cmp #8
    bcs @next
    sta play_space
    bra @next
@trigger:
    cmp #'K'
    bne @controls
    lda #1
    sta play_force
    jmp @next
@controls:
    cmp #'V'
    beq @control
    cmp #'P'
    beq @control
    cmp #'I'
    bne @tone
@control:
    lda play_sequence
    cmp #2
    beq @background_error
    jsr play_digits
    sta sound_value
    jsr play_control
    jmp @next
@tone:
    cmp #'R'
    bne :+
    lda #0
    bra @play
:
    sec
    sbc #'A'
    cmp #7
    bcc :+
    lda play_token
    jeq @next
    lda play_sequence
    cmp #2
    jne @next
@background_error:
    inc play_stopped
    bra @done
:
    tax
    lda chord_steps,x
    ora chord_octave
    sta sound_value
    jsr chord_peek
    bcs @natural
    cmp #'+'
    beq @sharp
    cmp #'#'
    beq @sharp
    cmp #'-'
    bne @natural
    inc chord_index
    dec sound_value
    lda sound_value
    and #15
    bne @natural
    lda sound_value
    beq @play
    sec
    sbc #4
    bra @play
@sharp:
    inc chord_index
    inc sound_value
    lda sound_value
    and #15
    cmp #13
    bne @natural
    lda sound_value
    clc
    adc #4
    bpl @play
    lda #0
    bra @play
@natural:
    lda sound_value
@play:
    jsr play_event
    jcc @next
@done:
    lda play_held
    beq :+
    jsr play_release
:
    lda play_stopped
    cmp #1
    rts
chord_steps: .byte 10,12,1,3,5,6,8

play_control:
    lda play_token
    ldx chord_mask
    cpx #7
    bne @psg
    cmp #'I'
    jeq fm_instrument
    cmp #'V'
    jeq fm_volume
    jmp fm_pan
@psg:
    cmp #'I'
    jeq psg_wave_basic
    cmp #'V'
    jeq psg_volume_basic
    jmp psg_pan_basic

; IRQ caller has selected bank 0. Preserve all scratch used by note output.
; A=packed BASIC pitch, Y=voice (high bit selects PSG).
bg_note_rom:
    pha
    phy
    lda sound_channel
    pha
    lda sound_value
    pha
    lda sound_value+1
    pha
    lda sound_mode
    pha
    ldx #0
@push:
    lda math_a,x
    pha
    inx
    cpx #4
    bne @push
    tsx
    lda $0109,x
    and #15
    sta sound_channel
    lda $010a,x
    sta sound_value
    stz sound_value+1
    lda $0109,x
    bmi @psg
    jsr fm_note
    bra @restore
@psg:
    ; VERA FX may own address port zero. Preserve its control register
    ; and disable FX while the existing PSG writer borrows the port.
    lda $9f25
    pha
    lda #4
    sta $9f25
    lda $9f25
    and #$0f
    cmp #4
    bne @plain
    lda $9f29
    pha
    stz $9f29
    jsr psg_note_basic
    pla
    sta $9f29
    bra @ctrl
@plain:
    jsr psg_note_basic
@ctrl:
    pla
    sta $9f25
@restore:
    ldx #3
@pop:
    pla
    sta math_a,x
    dex
    bpl @pop
    pla
    sta sound_mode
    pla
    sta sound_value+1
    pla
    sta sound_value
    pla
    sta sound_channel
    ply
    pla
    rts
