"""Build the bundled native plugin distribution from pinned upstream ZIPs."""
from pathlib import Path, PurePosixPath
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib, argparse
ROOT=Path(__file__).resolve().parents[1]
PINNED={
    'libraryx.koplugin':'d434d934cd348bb74fdda607d14a380f14c532a792ad1da0c5f6bd690bfedc6e',
    'deluxe-sync.koplugin':'fc438910cd1571c58b4fa8d41dccbe841081346e5aa8a6de71becc0e523bb3f5',
}
def upstream(path, module):
    assert hashlib.sha256(path.read_bytes()).hexdigest()==PINNED[module],f'Unexpected {module} archive'
    out={}
    with ZipFile(path) as z:
        assert z.testzip() is None
        for e in z.infolist():
            p=PurePosixPath(e.filename)
            if e.is_dir() or not p.parts or p.parts[0]!=module: continue
            assert not p.is_absolute() and '..' not in p.parts and '\\' not in e.filename
            assert (e.external_attr>>16)&0o170000 != 0o120000
            assert e.filename not in out
            out[e.filename]=z.read(e)
    assert module+'/_meta.lua' in out
    return out
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('libraryx',type=Path);parser.add_argument('deluxe',type=Path)
    parser.add_argument('output',type=Path)
    a=parser.parse_args()
    files={}
    files.update(upstream(a.libraryx,'libraryx.koplugin'))
    files.update(upstream(a.deluxe,'deluxe-sync.koplugin'))
    for p in (ROOT/'readerx.koplugin').rglob('*'):
        if p.is_file():files[p.relative_to(ROOT).as_posix()]=p.read_bytes()
    files['readerx.koplugin/SUITE_RU.txt']=(ROOT/'docs/SUITE_RU.txt').read_bytes()
    files['deluxe-sync.koplugin/i18n/ru.json']=(ROOT/'localization/deluxe-sync-0.2.0.7/deluxe-sync.koplugin/i18n/ru.json').read_bytes()
    with ZipFile(a.output,'w',ZIP_DEFLATED,compresslevel=9) as z:
        for name,data in sorted(files.items()):z.writestr(name,data)
    with ZipFile(a.output) as z:
        assert z.testzip() is None and all(z.read(n)==d for n,d in files.items())
    print(len(files),hashlib.sha256(a.output.read_bytes()).hexdigest())
if __name__=='__main__':main()
