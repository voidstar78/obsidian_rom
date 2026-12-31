"""Build separately licensed, unmodified upstream add-ons for banks 13–15.
See README.md and third_party/SOURCE.TXT for the exact source boundaries.
"""
import hashlib
from pathlib import Path
import os
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BANK = 16384


def compile_tools(work):
    # Only the pinned input list enters the build. No cached help, .o or ROMs.
    for line in (ROOT / 'third_party/SHA256SUMS').read_text().splitlines():
        digest, name = line.split('  ', 1)
        path = Path(name)
        if path.anchor or '..' in path.parts or path.suffix in ('.bin', '.o'):
            raise ValueError(f'Invalid source path {name}')
        data = (ROOT / path).read_bytes()
        if hashlib.sha256(data).hexdigest() != digest:
            raise ValueError(f'Source checksum mismatch for {name}')
        # Verify the BESCII files without copying them into the add-on build.
        if path.parts[:2] not in (('third_party', 'basload-rom'), ('third_party', 'x16-edit'), ('third_party', 'lzsa')):
            continue
        dest = work / path.relative_to('third_party')
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
    env = dict(os.environ, LC_ALL='C')
    for name in ('MAKEFLAGS', 'MFLAGS', 'MAKEFILES', 'GNUMAKEFLAGS'):
        env.pop(name, None)
    def make(project, *args):
        subprocess.run(['make', *args], cwd=work/project, env=env, check=True)
    make('lzsa', '-j2', 'CC=' + os.environ.get('HOSTCC', 'cc'))
    env['PATH'] = str(work / 'lzsa') + os.pathsep + env['PATH']
    make('x16-edit', 'rom')
    make('basload-rom')
    for name, count, digest in (
        ('x16-edit/build/x16edit-rom.bin', 2, '8f7be6d207761fc7b0101fae4ab709ee8cecef4118f10c67ae742bac40a8d50b'),
        ('basload-rom/build/basload-rom.bin', 1, 'cb54384e2b07a266cda22fb3f86a40a3da5d7917d59690f1414ac09c1d4b886d'),
    ):
        data = (work / name).read_bytes()
        actual = hashlib.sha256(data).hexdigest()
        print(actual, name)
        if len(data) != count * BANK or actual != digest:
            raise ValueError(f'Unexpected {name} build. Check compiler versions and sources.')
        yield data


def main(base, output):
    image = base.read_bytes()
    if len(image) != 13 * BANK or not image[4 * BANK:].startswith(b'OBSIDIAN-TOKENS\0'):
        raise ValueError('Expected Obsidian banks 0–12 with the BASIC table')
    if base.resolve() == output.resolve():
        raise ValueError('Use separate core and packed output paths')
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        work = Path(tmp).resolve()
        image += b''.join(compile_tools(work))
        packed = work / 'packed'
        packed.write_bytes(image)
        packed.replace(output)
    print(hashlib.sha256(image).hexdigest(), output)


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('usage: pack.py CORE OUTPUT')
    main(*map(Path, sys.argv[1:]))
