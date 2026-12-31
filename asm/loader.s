; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
.macpack longbranch

prg_directory = $84
prg_cluster = $86
prg_length = $87
prg_source = $89
prg_destination = $8b
prg_entry = $8d
prg_match = $8f

disk_read_root:
    stz ZP_LBA_LOW
    stz ZP_LBA_HIGH
    jsr sd_read
    jcs prg_fail
    lda SD_BUFFER+$1fe
    cmp #$55
    jne prg_fail
    lda SD_BUFFER+$1ff
    cmp #$aa
    jne prg_fail
    lda SD_BUFFER+$1c2
    cmp #$06
    jne prg_fail
    lda SD_BUFFER+$1c8
    ora SD_BUFFER+$1c9
    jne prg_fail
    lda SD_BUFFER+$1c6
    sta ZP_LBA_LOW
    ora SD_BUFFER+$1c7
    jeq prg_fail
    lda SD_BUFFER+$1c7
    cmp #$f0
    jcs prg_fail
    sta ZP_LBA_HIGH
    jsr sd_read
    jcs prg_fail
    lda SD_BUFFER+$013
    sta dir_volume_sectors
    lda SD_BUFFER+$014
    sta dir_volume_sectors+1
    ldx #10
@label:
    lda SD_BUFFER+$02b,x
    sta dir_volume_label,x
    dex
    bpl @label
    clc
    lda ZP_LBA_LOW
    adc #1
    sta dir_fat_lba
    lda ZP_LBA_HIGH
    adc #0
    sta dir_fat_lba+1
    ldx #7
@bpb:
    lda SD_BUFFER+$00b,x
    cmp prg_bpb,x
    jne prg_fail
    dex
    bpl @bpb
    lda SD_BUFFER+$016
    cmp #32
    jne prg_fail
    lda SD_BUFFER+$017
    jne prg_fail

    clc
    lda ZP_LBA_LOW
    adc #65
    sta ZP_LBA_LOW
    bcc @root
    inc ZP_LBA_HIGH
@root:
    jmp sd_read

prg_fetch:
    jsr disk_read_root
    jcs prg_fail
    stz prg_directory
    lda #>SD_BUFFER
    sta prg_directory+1
@entry:
    lda (prg_directory)
    jeq prg_fail
    cmp #$e5
    beq @next
    ldy #11
    lda (prg_directory),y
    and #$18
    bne @next
    ldy #10
@name:
    lda (prg_directory),y
    cmp (prg_match),y
    bne @next
    dey
    bpl @name
    bra @found
@next:
    clc
    lda prg_directory
    adc #32
    sta prg_directory
    bcc @entry
    inc prg_directory+1
    lda prg_directory+1
    cmp #>SD_BUFFER_END
    bne @entry
    jmp prg_fail

@found:
    ldy #26
    lda (prg_directory),y
    cmp #2
    jcc prg_fail
    cmp #128
    jcs prg_fail
    sta prg_cluster
    iny
    lda (prg_directory),y
    jne prg_fail
    iny
    lda (prg_directory),y
    sta prg_length
    iny
    lda (prg_directory),y
    sta prg_length+1
    iny
    lda (prg_directory),y
    iny
    ora (prg_directory),y
    jne prg_fail
    lda prg_length+1
    cmp #2
    bcc @under_512
    jne prg_fail
    lda prg_length
    jne prg_fail
    bra @load
@under_512:
    ; Any high byte of 1 allows all low bytes.
    lda prg_length+1
    bne @load
    lda prg_length
    cmp #1
    jcc prg_fail

@load:
@data_lba:
    lda prg_cluster
    dec a
    clc
    adc ZP_LBA_LOW
    sta ZP_LBA_LOW
    bcc @read
    inc ZP_LBA_HIGH
@read:
    jsr sd_read
    bcs prg_fail
    clc
    rts

prg_fail:
    sec
    rts

prg_bpb:
    .byte 0, 2, 1, 1, 0, 2, 16, 0
