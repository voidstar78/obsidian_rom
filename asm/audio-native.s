; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Bank 10 public audio entries.
; Register writes follow the R49 Sound Programming chapter.
.segment "AUDIO_API"
audio_api_start:
.res $06, $ff
    jmp api_fmplay
    jmp native_vib
    jmp api_voice
.res $09, $ff
    jmp api_psgplay
.res $0c, $ff
    jmp audio_kc_midi
.res $12, $ff
    jmp native_midi_kc
.res $09, $ff
    jmp audio_psg_midi
    jmp api_psg_init
.res $06, $ff
    jmp audio_psg_atten_guard
.res $06, $ff
    jmp audio_psg_volume_guard
.res $03, $ff
    jmp native_reset
.res 3, $ff
    jmp native_patch
.res 3, $ff
    jmp native_drum
    jmp native_play
    jmp native_atten
.res 3, $ff
    jmp native_pitch
    jmp native_pan
.res 3, $ff
    jmp audio_release
    jmp audio_trigger
    jmp audio_ym_write
    jmp api_fmchord
    jmp api_psgchord
.res $0c, $ff
    jmp audio_initialize_guard
    jmp audio_psg_fast_guard
    jmp audio_ym_type

.assert audio_api_start = $c000, lderror, "audio API displaced"
.assert *-audio_api_start = $a8, error, "audio API size changed"
.segment "AUDIO"
audio_raw = native_workspace+$18
audio_atten = native_workspace+$28
audio_value = native_workspace+$38
audio_reg = native_workspace+$39

; Persistent YM state in bank 0, between lookup hints and editor state.
; Base TL is indexed by YM register $60..$7F, in register order.
ym_base_level = $a740
ym_attenuation = ym_base_level+32
ym_refresh_mask = ym_attenuation+8
ym_drum_layers = ym_refresh_mask+1
.assert var_hints+var_hint_count <= ym_base_level, error, "YM shadow overlaps BASIC hints"
.assert ym_drum_layers < pf_lengths, error, "YM shadow overlaps editor state"

audio_initialize:
    php
    sei
    ldx #15
@shadow:
    stz audio_raw,x
    stz audio_atten,x
    dex
    bpl @shadow
    stz $9f25
    lda #$c0
    sta $9f20
    lda #$f9
    sta $9f21
    lda #$11
    sta $9f22
    ldx #64
@clear:
    stz $9f23
    dex
    bne @clear
    plp
    rts

audio_ym_type:
    lda #0 ; R49 emulates the YM2151; hardware detection is pending.
    rts



; Register 8 uses bits 0..2 for the channel and 3..6 for key-on.
audio_trigger:
    bcs @direct
    jsr audio_release
    bcs audio_invalid
@direct:
    cmp #8
    bcs audio_invalid
    pha
    ora #$78
    phx
    ldx #8
    jsr audio_ym_write
    plx
    pla
    rts
audio_release:
    cmp #8
    bcs audio_invalid
    phx
    ldx #8
    jsr audio_ym_write
    plx
    rts
audio_invalid:
    sec
    rts

; Hold off IRQs through the register/data pair and any shadow updates.
; Pitch, key and other unrelated writes never switch RAM banks.
audio_ym_write:
    php
    sei
    cpx #$20
    bcc @direct
    cpx #$28
    bcc @shadow
    cpx #$60
    bcc @direct
    cpx #$80
    bcs @direct
@shadow:
    pha
    phx
    phy
    ldy $00
    phy
    stz $00
    cld
    cpx #$60
    bcc @control
    and #$7f
    sta ym_base_level-$60,x
    jsr ym_apply_level
    bra @restore
@control:
    jsr ym_write_control
@restore:
    ply
    sty $00
    ply
    plx
    pla
    bra @finish
@direct:
    jsr ym_send
@finish:
    bcs @failed
    plp
    clc
    ora #0
    rts
@failed:
    plp
    sec
    ora #0
    rts

; Channel control determines which TL registers contribute to the mix.
; With active attenuation, refresh operators whose output role changed.
ym_write_control:
    jsr ym_send
    bcs @done
    pha
    txa
    and #7
    tay
    lda fm_control,y
    and #7
    tax
    pla
    pha
    eor fm_control,y
    and #$3f
    beq @same_voice
    jsr ym_clear_drum_layer
@same_voice:
    pla
    sta fm_control,y
    and #7
    pha
    lda ym_attenuation,y
    beq @unchanged
    lda ym_carriers,x
    plx
    eor ym_carriers,x
    jmp ym_refresh_levels
@unchanged:
    pla
    clc
@done:
    rts

; Reset the percussion layer when a channel takes a new patch.
ym_clear_drum_layer:
    lda ym_channel_bit,y
    trb ym_drum_layers
    rts

ym_channel_bit: .byte $01,$02,$04,$08,$10,$20,$40,$80

; A is the operator mask, Y is the channel. Visit TL registers in order.
ym_refresh_levels:
    sta ym_refresh_mask
    tya
    ora #$60
    tax
@operator:
    lsr ym_refresh_mask
    bcc @next
    jsr ym_apply_level
    bcs @done
@next:
    txa
    adc #8                      ; Carry was clear on either path.
    tax
    lda ym_refresh_mask
    bne @operator
    clc
@done:
    rts

; X is the TL register. Use unattenuated TL for the modulators.
ym_apply_level:
    txa
    and #7
    tay
    lda ym_attenuation,y
    beq @base
    lda fm_control,y
    and #7
    tay
    lda ym_carriers,y
    pha
    txa
    lsr
    lsr
    lsr
    and #3
    tay
    pla
    and ym_operator_bit,y
    beq @base
    txa
    and #7
    tay
    lda ym_base_level-$60,x
    clc
    adc ym_attenuation,y
    bpl @send
    lda #127
    bra @send
@base:
    lda ym_base_level-$60,x
@send:
    jmp ym_send

; Operator order is M1, M2, C1, C2. C2 is a carrier in every algorithm.
ym_carriers:
    .byte %1000,%1000,%1000,%1000,%1100,%1110,%1110,%1111
ym_operator_bit:
    .byte 1,2,4,8

ym_send:
    phy
    ldy #0
@wait:
    bit $9f41
    bpl @ready
    dey
    bne @wait
    ; An absent or stuck YM must not hold up cold startup.
    ply
    ora #0                  ; Return N/Z from the caller's value.
    sec
    rts
@ready:
    stx $9f40
    ply
    ora #0
    clc                     ; Preserve the address-to-data port spacing.
    sta $9f41
    rts

; A=value, X=register offset. Keep A and X.
audio_psg_fast:
    pha
    txa
    clc
    adc #$c0
    sta $9f20
    txa
    and #3
    cmp #2
    beq @volume
    pla
    sta $9f23
    rts
@volume:
    txa
    lsr
    lsr
    tay
    pla
    pha
    sta audio_raw,y
    and #$c0
    sta audio_value
    lda audio_raw,y
    and #$3f
    sec
    sbc audio_atten,y
    bcs :+
    lda #0
:
    ora audio_value
    sta $9f23
    pla
    rts

audio_psg_atten:
    tay
    txa
    and #$3f
    sta audio_atten,y
    lda audio_raw,y
    bra audio_psg_voice
audio_psg_volume:
    tay
    txa
    and #$3f
    sta audio_value
    lda audio_raw,y
    and #$c0
    ora audio_value
audio_psg_voice:
    php
    sei
    pha
    tya
    asl
    asl
    ora #2
    sta audio_reg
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
    lda $0105,x
    ldx audio_reg
    jsr audio_psg_fast
    pla
    sta $9f22
    pla
    sta $9f21
    pla
    sta $9f20
    pla
    sta $9f25
    pla
    plp
    rts


.macro audio_bank0 entry, handler
entry:
    pha
    phx
    lda $00
    pha
    stz $00
    tsx
    lda $0101+1,x
    pha
    lda $0103,x
    plx
    jsr handler
    jmp audio_bank0_restore
.endmacro

; Keep handler registers and status while removing the three saved
; entry bytes. Y carries handler results and stays untouched.
audio_bank0_restore:
    php
    pha
    phx
    tsx
    lda $0104,x
    sta $00
    lda $0101,x
    sta $0104,x
    lda $0102,x
    sta $0105,x
    lda $0103,x
    sta $0106,x
    inx
    inx
    inx
    txs
    plx
    pla
    plp
    rts
audio_bank0 audio_psg_atten_guard, audio_psg_atten
audio_bank0 audio_psg_volume_guard, audio_psg_volume
audio_bank0 audio_initialize_guard, audio_initialize
audio_bank0 audio_psg_fast_guard, audio_psg_fast

; YM init independent of BASIC patch selection. Start with fast
; releases and key-off before clearing parameters. Preserve A/X/Y.
audio_ym_init:
    php
    sei
    pha
    phx
    phy
    ldx #$e0
    lda #15
@release:
    jsr audio_ym_write
    bcs @error
    inx
    bne @release
    ldx #8
    lda #7
@off:
    jsr audio_ym_write
    bcs @error
    dec
    bpl @off
    ; Clear timer control, noise, both LFO depths and waveform.
    ldx #$0f
    lda #0
@global:
    jsr audio_ym_write
    bcs @error
    inx
    cpx #$1c
    bne @global
    ldx #$19
    lda #$80
    jsr audio_ym_write
    bcs @error
    ldx #$20
    lda #$c0
@register:
    jsr audio_ym_write
    bcs @error
    cpx #$27                  ; last channel control register
    bne :+
    lda #0
:
    inx
    bne @register
    ply
    plx
    pla
    plp
    clc
    rts
@error:
    ply
    plx
    pla
    plp
    sec
    rts

audio_kc_midi:
    cpx #128
    bcs @bad
    lda sound_kc_midi,x
    bmi @bad
    tax
    clc
    rts
@bad:
    sec
    rts

; Find the largest quantized semitone <= the PSG phase increment.
; Linear interpolation within this interval approximates the log pitch.
audio_psg_midi:
    php
    sei
    cld
    pha
    .repeat 4,i
        lda $02+i
        pha
    .endrepeat
    stx $02
    sty $03
    ldx #128
    lda $03
@find:
    cmp sound_phase_hi,x
    bcc @lower
    bne @found
    lda $02
    cmp sound_phase_lo,x
    bcs @found
    lda $03                  ; Restore the high byte after a low-byte miss.
@lower:
    dex
    bpl @find
    bra @bad
@found:
    txa
    bmi @bad                 ; $80 is the upper range sentinel.
    lda $02                  ; Both successful compares left carry set.
    sbc sound_phase_lo,x
    sta $02
    lda $03
    sbc sound_phase_hi,x
    sta $03
    lda sound_phase_lo+1,x   ; The selected lower bound cannot borrow.
    sbc sound_phase_lo,x
    sta $04
    lda sound_phase_hi+1,x
    sbc sound_phase_hi,x
    sta $05
    lda #1
@bit:
    asl $02
    rol $03
    pha
    sec
    lda $02
    sbc $04
    tay
    lda $03
    sbc $05
    bcc :+
    sty $02
    sta $03
:
    pla
    rol
    bcc @bit
    tay
    clc
    bra @restore
@bad:
    sec
@restore:
    .repeat 4,i
        pla
        sta $05-i
    .endrepeat
    pla
    bcs :+
    plp
    clc
    rts
:
    plp
    sec
    rts

audio_nmi:
    rti
.segment "AUDIO_VECTORS"
    .word audio_nmi, reset, irq_entry

.segment "AUDIO"
; Public FM pitch conversion, C#0 through C8 inclusive.
native_midi_kc:
    cpx #13
    bcc @bad
    cpx #109
    bcs @bad
    lda native_kc_table-13,x
    tax
    clc
    rts
@bad:
    sec
    rts
native_kc_table:
.repeat 8,oct
    .repeat 12,k
        .byte oct*16+k+(k/3)
    .endrepeat
.endrepeat

native_vib:
    cpx #128
    bcs @bad
    phx
    ldx #$18
    jsr audio_ym_write
    pla
    inx
    jsr audio_ym_write
    ora #$80
    jsr audio_ym_write
    ldx #$1b
    lda #2
    jmp audio_ym_write
@bad:
    sec
    rts

native_play:
    bcs native_pitch
    jsr native_pitch
    bcs @bad                   ; Success also selects retrigger.
    jmp audio_trigger
@bad:
    rts
native_pitch:
    cmp #8
    bcs @bad
    jsr native_pitch_decay
    bcs @bad
    pha
    phx
    ora #$28
    tax
    pla
    jsr audio_ym_write
    bcs @out
    txa
    eor #$18                  ; YM register $28–$2F -> $30–$37
    tax
    tya
    jsr audio_ym_write
@out:
    pla
@bad:
    rts

; Numbered piano patches select the second-decay rate by the three
; octave bits in the YM key code. Other patches use their loaded rates.
native_pitch_decay:
    pha
    phy
    tay
    lda $00
    pha
    stz $00
    lda native_level,y
    asl
    asl                         ; Bit 6 selects pitch-dependent decay.
    pla
    sta $00
    bcc @done

    phx
    txa
    and #$7f
    cmp #$21                    ; YM D2
    bne @octave
    lda #6
    bra @rate
@octave:
    lsr                         ; Bit 7 was cleared before the D2 check.
    lsr
    lsr
    lsr
    tax
    lda piano_decay_rate,x
@rate:
    pha
    tya
    ora #$d8                    ; C2 second-decay register
    tax
    pla
    jsr audio_ym_write
    plx
@done:
    ply
    pla
    rts

piano_decay_rate:
    .byte 7,7,7,7,7,8,8,8

audio_bank0 native_patch, native_patch_rom
audio_bank0 native_pan, native_pan_rom
audio_bank0 native_atten, native_atten_rom
audio_bank0 native_drum, native_drum_rom

; Numbered presets use our BASIC operator envelopes. Pointer patches
; are unsupported and explicitly return carry set.
native_patch_rom:
    jcc native_error
    cmp #8
    jcs native_error
    cpx #162
    jcs native_error
    sta sound_channel
    txa
    cmp #128
    bcc @gm
    ldy #percussion
    cmp #160
    bne @patch
    ldy #pure
    bra @patch
@gm:
    ldx #gm_override_count-1
@lookup:
    cmp gm_override_program,x
    beq @override
    dex
    bpl @lookup
    lsr
    lsr
    lsr
    tax
    ldy gm_family,x
    bra @patch
@override:
    ldy gm_override_voice,x
    lda gm_override_full,x
    jne native_numbered_full_patch
@patch:
    sty sound_value
    lda #1
    cpy #pure
    bne :+
    dec
:
    sta sound_mode
    jsr fm_patch
    ldy sound_value
    ldx sound_channel
    lda voice_trim,y
    sta native_level,x
    ldx #0
@operator:
    phx
    lda voice_register,x
    ora sound_channel
    tax
    lda voice_data,y
    jsr audio_ym_write
    plx
    jcs native_error
    iny
    inx
    cpx #voice_width
    bne @operator
    ; For two carriers, copy C2 attack, decay, sustain and release to
    ; C1. Algorithm 4 leaves M1 muted, so C1 supplies a clean fundamental.
    ldx sound_channel
    lda native_level,x
    bpl @ready
    ldy sound_value
    ldx #3                  ; odd entries from $98 on are C2 envelope
@stack:
    phx
    lda voice_register,x
    eor #8                  ; C2 -> C1
    ora sound_channel
    tax
    lda voice_data+3,y
    jsr audio_ym_write
    plx
    bcs native_error
    iny
    iny
    inx
    inx
    cpx #voice_width
    bcc @stack
@ready:
    ; Preset trim is the carrier base TL. Keep the current channel gain.
    ; Return the patch-loader's original Y value after updating the TLs.
    phy
    ldy sound_channel
    tya
    ora #$78
    tax
    lda native_level,y
    and #$3f
    jsr audio_ym_write
    bcs @finish
    lda native_level,y
    bpl @finish
    tya
    ora #$70
    tax
    lda native_level,y
    and #$3f
    jsr audio_ym_write
@finish:
    ply
    bcs native_error
    ldx #0
    lda sound_channel
    rts

native_atten_rom:
    cmp #8
    bcs native_error
    cpx #128
    bcs native_error
    php
    sei
    cld
    pha
    phx
    phy
    tay
    txa
    sta ym_attenuation,y
    lda fm_control,y
    and #7
    tax
    lda ym_carriers,x
    jsr ym_refresh_levels
    ply
    plx
    pla
    bcs @failed
    plp
    clc
    rts
@failed:
    plp
    sec
    rts
native_error:
    sec
    rts

native_pan_rom:
    cmp #8
    bcs native_error
    cpx #4
    bcs native_error
    tay
    ora #$20
    pha
    lda fm_control,y
    and #$3f
    ora native_pan_bits,x
    plx
    jmp audio_ym_write
native_pan_bits: .byte 0,$40,$80,$c0

; Approximate percussion using a decaying patch and note-dependent pitch.
native_drum_rom:
    cmp #8
    bcs native_error
    cpx #0
    bne :+
    jmp audio_release
:
    cpx #25
    bcc native_error
    cpx #88
    bcs native_error
    phx
    ldx #112
    sec
    jsr native_patch_rom
    plx
    jsr native_midi_kc
    ldy #0
    lda sound_channel
    clc
    jmp native_play


; System bank 0. Keep the carrier TL separate from the channel gain.
native_level = native_workspace+$f8
.assert native_level > ren_old_length, error, "FM levels overlap REN"
.assert native_level+8 <= SD_BUFFER, error, "FM levels overlap SD buffer"
audio_bank0 native_reset, native_reset_rom
native_reset_rom:
    php
    sei
    jsr play_reset
    jsr ym_clear_shadows
    jsr audio_ym_init
    bcs @failed
    plp
    clc
    rts
@failed:
    plp
    sec
    rts

; Both BASIC and the public YM initializer reset gain and patch state.
ym_clear_shadows:
    stz ym_drum_layers
    ldx #31
@levels:
    stz ym_base_level,x
    dex
    bpl @levels
    ldx #7
@channels:
    stz native_level,x
    stz ym_attenuation,x
    lda #$c0
    sta fm_control,x
    dex
    bpl @channels
    rts

; A is the one-based patch offset and Y is the historical return value.
native_numbered_full_patch:
    phy
    dec
    tay
    jsr native_full_patch
    ply
    ldx #0
    lda sound_channel
    rts

; Y is the offset of an internal 26-byte patch. The first bytes are
; feedback/algorithm and PMS/AMS, followed by the operator register rows.
; Keep the caller's pan selection and the public YM attenuation state.
native_full_patch:
    php
    cld
    jsr fm_key_off
    bcs @failed
    phy
    ldy sound_channel
    jsr ym_clear_drum_layer
    ply
    ldx sound_channel
    stz native_level,x
    lda fm_control,x
    and #$c0
    ora native_full_patches,y
    pha
    txa
    ora #$20
    tax
    pla
    jsr audio_ym_write
    bcs @failed
    txa
    ora #$18
    tax
    iny
    lda native_full_patches,y
    jsr audio_ym_write
    bcs @failed

    lda sound_channel
    ora #$40
    tax
@operator:
    iny
    lda native_full_patches,y
    jsr audio_ym_write
    bcs @failed
    txa
    adc #8                       ; A successful write cleared carry.
    tax
    bcc @operator
    plp
    clc
    rts
@failed:
    plp
    sec
    rts

native_full_patches:
church_organ:
    .byte $04,0                  ; Independent pairs, no LFO sensitivity.
    .byte 1,3,2,1                ; DT1/MUL: muted M1, M2, octave C1, C2
    .byte 127,38,14,12            ; Total levels
    .byte 31,26,12,26            ; Key scaling and attack
    .byte 0,0,0,0                ; First decay
    .byte 0,0,0,0                ; Sustain decay
    .byte $0f,10,6,6             ; Sustain levels and release rates
.assert *-church_organ = 26, error, "Church Organ patch size"
vibraphone:
    .byte $04,0                  ; Separate strike and resonating bar.
    .byte 1,4,2,1                ; DT1/MUL: muted M1, M2, strike C1, body C2
    .byte 127,44,17,1            ; Total levels
    .byte 31,31,31,31            ; Key scaling and attack
    .byte 0,19,18,11             ; First decay
    .byte 0,9,10,10              ; Second decay
    .byte $0f,$7a,$9a,$48        ; Sustain levels and release rates
.assert *-vibraphone = 26, error, "Vibraphone patch size"
.assert *-native_full_patches <= 256, error, "Full patches exceed Y"

; Original algorithm 4 patches using the M2/C2 pair. Ratios, modulation
; depth, attack, decay, sustain and release are independent per family.
voice_register:
    .byte $48,$68,$88,$98,$a8,$b8,$c8,$d8,$e8,$f8
voice_width = *-voice_register
voice_trim:
voice_data = voice_trim+1
.macro timbre label,trim,ratio,depth,ma,ca,md,cd,ms,cs,mr,cr
label = *-voice_trim
    .byte trim,ratio,depth,ma,ca,md,cd,ms,cs,mr,cr
.endmacro
    timbre piano,11,2,34,31,30,16,10,8,6,$6b,$59
    timbre bell,13,5,39,31,31,17,12,10,6,$89,$69
    timbre organ,15,3,38,27,26,0,0,0,0,10,10
    timbre guitar,10,3,30,31,31,18,11,9,8,$8b,$5a
    timbre bass,9,2,28,31,31,17,10,7,5,$5c,$3c
    timbre strings,14,6,25,25,24,7,6,0,0,$2a,$19
    timbre pluck,1,3,26,31,31,15,10,9,13,$58,$3c
    timbre brass,12,1,25,25,26,10,8,0,0,$3b,$1b
    timbre reed,13,2,29,25,26,10,6,0,0,$2a,$1b
    timbre flute,15,2,46,25,24,9,6,0,0,$2b,$1a
    timbre lead,13,3,27,30,30,9,7,0,0,$3a,$19
    timbre pad,14,3,34,20,19,6,4,0,0,$29,$17
    timbre percussion,9,7,23,31,31,25,21,21,20,$be,$ae
    timbre pure,8,1,127,31,31,0,0,0,0,15,15
    ; Independent envelopes for percussive keys, orchestral percussion,
    ; sustained vocals and harp. The high bit selects a second carrier.
dual = $80
pitch_decay = $40
    timbre honky,2,3,28,31,31,19,14,11,10,$9b,$89
    timbre timpani,dual,2,25,31,31,17,11,11,10,$ab,$8a
    timbre choir,dual+1,3,31,22,19,10,9,0,0,$3a,$37
    timbre harp,10,3,30,31,31,14,9,7,7,$68,$57
    timbre grand_piano,pitch_decay+1,2,34,31,$9e,16,8,8,7,$6b,$66
    timbre harmonica,6,3,38,27,26,0,0,0,0,10,11
    timbre bandoneon,7,3,38,27,26,0,0,0,0,10,11
.assert *-voice_trim <= 256, error, "FM program offsets exceed Y"

; Programs with individual envelopes or carrier levels.
gm_override_program:
    .byte 0,3,11,19,22,23,45,46,47,53
gm_override_count = *-gm_override_program
gm_override_voice:
    .byte grand_piano,honky,bell+voice_width,organ+voice_width,harmonica,bandoneon,pluck,harp,timpani,choir
.assert *-gm_override_voice = gm_override_count, error, "FM override tables differ"
; Zero selects the compact voice above. A complete patch supplies
; its one-based offset here and the preset's historical Y result above.
gm_override_full:
    .byte 0,0,vibraphone-native_full_patches+1,church_organ-native_full_patches+1,0,0,0,0,0,0
.assert *-gm_override_full = gm_override_count, error, "FM full override table differs"
gm_family:
    .byte piano,bell,organ,guitar,bass,strings,strings,brass
    .byte reed,flute,lead,pad,bell,pluck,percussion,percussion

.segment "AUDIO"
; Public low-RAM play-string entries use the same sequencer as BASIC.
audio_bank0 api_psg_init, psg_init_basic
api_voice:
    phx
    pha
    lda $00
    pha
    stz $00
    tsx
    lda $0102,x
    sta play_voice
    pla
    sta $00
    pla
    plx
    rts
.macro play_entry entry,mask,mode
entry:
    pha
    lda #mask
    pha
    lda #mode
    bra api_enter
.endmacro
play_entry api_fmchord,7,0
play_entry api_psgchord,15,0
play_entry api_fmplay,7,1
play_entry api_psgplay,15,1
api_enter:
    php
    sei
    pha
    lda $00
    pha
    stz $00
    stx play_address
    sty play_address+1
    tsx
    lda $0102,x
    sta play_sequence
    lda $0104,x
    sta chord_mask
    and play_voice
    sta sound_channel
    lda string_source
    pha
    lda string_source+1
    pha
    lda string_source_bank
    pha
    lda string_first_length
    pha
    lda $0105,x
    sta string_first_length
    stz string_source_bank
    lda play_address
    sta string_source
    lda play_address+1
    sta string_source+1
    lda $0103,x
    pha
    plp
    jsr chord_parse
    sei
    pla
    sta string_first_length
    pla
    sta string_source_bank
    pla
    sta string_source+1
    pla
    sta string_source
    pla
    sta $00
    pla
    plp
    pla
    pla
    rts
