"""Common header for generated assembly includes."""

ASM_HEADER = """; Obsidian ROM / Sanctum BASIC
; SPDX-License-Identifier: BSD-2-Clause
;--------------------------------------------------------
"""


def write_include(path, body):
    """Keep generated files identical on Windows and Unix."""
    path.write_bytes((ASM_HEADER + body).replace("\r\n", "\n").encode("utf-8"))
