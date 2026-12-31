; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
; Silver cross adapted from the user's B1 reference. Each row uses X16
; CHROUT in normal video. The center uses PETSCII dark gray ($97).
sanctum_g1_petscii:
    .byte $98,$20,$20,$B0,$60,$AE,$0D
    .byte $98,$20,$20,$7D,$20,$9B,$7D,$0D
    .byte $98,$B0,$60,$9B,$60,$05,$60,$7D,$98,$60,$AE,$0D
    .byte $98,$7D,$20,$05,$7D,$97,$A6,$05,$7D,$20,$98,$7D,$0D
    .byte $98,$AD,$60,$05,$7D,$60,$9B,$60,$98,$60,$BD,$0D
    .byte $9B,$20,$20,$7D,$20,$98,$7D,$0D
    .byte $98,$20,$20,$AD,$60,$BD,$0D
sanctum_g1_length = * - sanctum_g1_petscii

; Previous colorful logo retained as a source reference.
; ; X16 CHROUT, normal video, start at column 0. Length excludes any terminator.
; sanctum_g1_petscii:
;     .byte $9C,$B0,$60,$B2,$60,$60,$60,$AE,$0D ; 1 Purple
;     .byte $9A,$7D,$B0,$BD,$B0,$60,$AE,$7D,$0D ; 2 Light blue
;     .byte $9F,$7D,$7D,$B0,$B1,$AE,$7D,$7D,$0D ; 3 Cyan
;     .byte $1E,$7D,$7D,$7D,$9B,$A6,$1E,$7D,$7D,$7D,$0D ; 4 Green / light gray / green
;     .byte $9E,$7D,$7D,$AD,$60,$BD,$7D,$7D,$0D ; 5 Yellow
;     .byte $81,$7D,$AD,$60,$60,$B2,$BD,$7D,$0D ; 6 Orange
;     .byte $1C,$AD,$60,$60,$60,$B1,$60,$BD,$0D ; 7 Red
; sanctum_g1_length = * - sanctum_g1_petscii
