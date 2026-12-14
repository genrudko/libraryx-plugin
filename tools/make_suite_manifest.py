"""Generate the update manifest for the verified full Suite archive."""
from pathlib import Path
from zipfile import ZipFile
import argparse, hashlib, json, re
root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser()
parser.add_argument("archive",type=Path)
parser.add_argument("--notes",default="")
args=parser.parse_args()
archive=args.archive
version=re.search(r'version\s*=\s*"([^"]+)"',(root/'readerx.koplugin/_meta.lua').read_text()).group(1)
assert re.fullmatch(r'\d+\.\d+\.\d+(?:-beta\.\d+)?',version)
assert f'VERSION="{version}"' in (root/'readerx.koplugin/readerxupdater.lua').read_text()
beta=re.search(r'-beta\.(\d+)$',version)
expected=f'ReaderX-Suite-beta.{beta[1]}.zip' if beta else f'ReaderX-Suite-{version}.zip'
assert archive.name==expected
with ZipFile(archive) as z:
    assert z.testzip() is None
    assert set(p.split('/')[0] for p in z.namelist())=={'readerx.koplugin','libraryx.koplugin','deluxe-sync.koplugin'}
    assert f'version = "{version}"' in z.read('readerx.koplugin/_meta.lua').decode()
    for module in ('readerx','libraryx','deluxe-sync'):
        assert f'{module}.koplugin/main.lua' in z.namelist()
    assert 'deluxe-sync.koplugin/i18n/ru.json' in z.namelist()
    assert 'readerx.koplugin/certs/ca-bundle.crt' in z.namelist()
    assert z.read('readerx.koplugin/certs/ca-bundle.crt') == (root/'readerx.koplugin/certs/ca-bundle.crt').read_bytes()
data=archive.read_bytes()
assert 0<len(data)<=32*1024*1024 and len(args.notes.encode())<=4000
manifest=dict(schema=1,version=version,file=archive.name,size=len(data),
              sha256=hashlib.sha256(data).hexdigest(),notes=args.notes)
out=archive.parent/'suite-update.json'
tmp=out.with_suffix('.json.tmp')
tmp.write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
tmp.replace(out)
print(out,manifest['sha256'])
