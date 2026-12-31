; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
.segment "CODE"
loop_depth = basic_low_workspace+14
basic_resume = basic_low_workspace+15
basic_more = basic_low_workspace+16
loop_stack = $bc00 ; system RAM bank 0
loop_stride = 14
loop_max = 8
loop_slot = basic_low_workspace+17
loop_variable = basic_low_workspace+18
loop_initial = $bcf0
frame_limit = 1
frame_step = 6
frame_line = 11
frame_resume = 13
loop_delimiter = $b740

