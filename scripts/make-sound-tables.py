"""Calculate tables from the published VERA rate and equal temperament."""
import math
from pathlib import Path
from asm_header import ASM_HEADER

psg_scale = 2**17 / 48828.125
key = (0, 1, 2, 4, 5, 6, 8, 9, 10, 12, 13, 14)

def fm_pitch(hz):
    midi64 = round((69 + 12 * math.log2(hz / 440)) * 64)
    n, fraction = divmod(min(96 * 64 - 1, max(0, midi64 - 13 * 64)), 64)
    return (n // 12 * 16 + key[n % 12], fraction * 4)

def lines(name, values, directive, width):
    return [name + ':'] + [
        f'    .{directive} ' + ','.join(f'${v:0{width}x}' for v in values[i:i+12])
        for i in range(0, len(values), 12)
    ]

fm = [v for hz in range(17, 4435) for v in fm_pitch(hz)]
notes = [0 if not 1 <= n % 16 <= 12 else
         int(440 * 2**((12 * (n // 16 + 1) + n % 16 - 1 - 69) / 12) * psg_scale)
         for n in range(128)]
low = [round(n * psg_scale * 256) for n in range(256)]
high = [round(n * 256 * psg_scale * 256) for n in range(96)]
out = lines('sound_fm_pitch', fm, 'byte', 2) + lines('sound_psg_notes', notes, 'word', 4)
for label, table in (('low', low), ('high', high)):
    for index, part in enumerate(('frac', 'lo', 'hi')):
        out += lines(f'sound_psg_{label}_{part}', [(v >> (8*index)) & 255 for v in table], 'byte', 2)
# Invalid KC gaps remain outside the 7-bit MIDI range.
kc = [13+12*(n//16)+key.index(n%16) if n%16 in key else 255 for n in range(128)]
phase = [math.ceil(440*psg_scale*2**((n-69)/12)) for n in range(129)]
out += lines('sound_kc_midi',kc,'byte',2)
out += lines('sound_phase_lo',[n&255 for n in phase],'byte',2)
out += lines('sound_phase_hi',[n>>8 for n in phase],'byte',2)
Path('asm/sound-tables.inc').write_text(ASM_HEADER + '\n'.join(out) + '\n')
