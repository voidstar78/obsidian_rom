; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "FAT_CORE"
fat32_cluster_lba_rom:
    lda fat_cluster
    sec
    sbc #2
    sta fat_work
    lda fat_cluster+1
    sbc #0
    sta fat_work+1
    lda fat_cluster+2
    sbc #0
    sta fat_work+2
    lda fat_cluster+3
    sbc #0
    sta fat_work+3

    ldx fat_shift
    beq @add_base
@shift_loop:
    lda fat_work
    asl a
    sta fat_work
    lda fat_work+1
    rol a
    sta fat_work+1
    lda fat_work+2
    rol a
    sta fat_work+2
    lda fat_work+3
    rol a
    sta fat_work+3
    dex
    bne @shift_loop

@add_base:
    clc
    lda fat_data_lba
    adc fat_work
    sta fat_work
    lda fat_data_lba+1
    adc fat_work+1
    sta fat_work+1
    lda fat_data_lba+2
    adc fat_work+2
    sta fat_work+2
    lda fat_data_lba+3
    adc fat_work+3
    sta fat_work+3

    rts

.segment "CODE"
