; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; fl_snapshot - snapshot FATLBA fields into fl_data, fl_sector, fl_shift
;
; Inputs:
;   current_lba: 4 little-endian bytes (LBA address)
;   current_cluster: 4 little-endian bytes (cluster number)
;   sector_index: 1 byte (sector index within cluster)
;   sectors_per_cluster: 1 byte (nonzero power of two, 1..128)
;
; Outputs:
;   fl_data: 4 LBA bytes, 4 cluster bytes (little-endian)
;   fl_sector: sector_index
;   fl_shift: log2(sectors_per_cluster)
;
; Clobbers: X, Y, A, P
;
; No segment directive
;
; Copy via a single X loop

fl_snapshot:
        ldx     #0
@loop:
        lda     current_lba,x
        sta     fl_data,x
        inx
        cpx     #4
        bne     @loop

        ldx     #0
@loop2:
        lda     current_cluster,x
        sta     fl_data+4,x
        inx
        cpx     #4
        bne     @loop2

; Host completion after the model reached its generation limit.
        lda     sector_index
        sta     fl_sector
        lda     sectors_per_cluster
        ldx     #0
@shift:
        lsr
        beq     @done
        inx
        bra     @shift
@done:
        stx     fl_shift
        rts
