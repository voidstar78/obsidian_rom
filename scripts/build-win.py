from pathlib import Path
import os, subprocess, sys, tempfile, shutil, hashlib
home=Path(__file__).resolve().parents[1]
src=home
out=home/'build'
env=dict(os.environ, PYTHONUTF8='1', PYTHONPATH=sys.argv[1], CHERE_INVOKING='1')
bash=Path(os.getenv('MSYS2_ROOT','C:/msys64'))/'usr/bin/bash.exe'
cc=Path(os.getenv('CC65_BIN',str(home.parent.parent/'c_code/cc65-snapshot-win32/bin')))
env['PATH']=str(cc)+os.pathsep+str(Path(sys.executable).parent)+os.pathsep+env['PATH']
with tempfile.TemporaryDirectory(prefix='obs-build-') as td:
    tmp=Path(td)
    for f in src.iterdir():
        if f.is_file() and f.suffix in {'.sh','.json'}:
            shutil.copy2(f,tmp/f.name)
    for f in ('asm','data','scripts','third_party'):
        shutil.copytree(src/f,tmp/f,ignore=shutil.ignore_patterns('*.bin','*.BIN','__pycache__'))
    assert not list(tmp.rglob('*.bin')), 'Unexpected binary input'
    code="""export PATH=/usr/bin:/ucrt64/bin:$PATH
python3() { python "$@"; }
export -f python3
bash build.sh
"""
    subprocess.run([str(bash),'-c',code],cwd=tmp,env=env,check=True)
    rom=tmp/'boot-with-tools.bin'
    out.mkdir(exist_ok=True)
    for name in ('boot.bin','boot-with-tools.bin','boot.map','boot.labels','boot.lst','SHA256SUMS'):
        shutil.copy2(tmp/name,out/name)
    print('Rebuilt SHA256',hashlib.sha256(rom.read_bytes()).hexdigest())
    if (src/'ROM.BIN').exists():
        print('Matches supplied ROM.BIN:',rom.read_bytes()==(src/'ROM.BIN').read_bytes())


