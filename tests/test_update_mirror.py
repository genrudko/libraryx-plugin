"""Filesystem tests for atomic publication and fail-closed verification."""
import importlib.util
import io
import json
import hashlib
from pathlib import Path
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("mirror", ROOT / "server/update-mirror/sync_mirror.py")
mirror = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mirror)

def candidate(version):
    b = io.BytesIO()
    with zipfile.ZipFile(b, "w") as z:
        for module in mirror.MODULES:
            z.writestr(module + "/main.lua", "return {}")
            z.writestr(module + "/_meta.lua", 'return {version="'+version+'"}')
        z.writestr("deluxe-sync.koplugin/i18n/ru.json", "{}")
    data = b.getvalue()
    m = {"schema":1,"version":version,"file":"ReaderX-Suite-"+version+".zip","size":len(data),"sha256":hashlib.sha256(data).hexdigest()}
    return {mirror.MANIFEST:json.dumps(m).encode(),m["file"]:data}

def reader(files):
    return lambda n,limit: files[n][:limit+1]

def rejected(fn):
    try:
        fn()
    except (AssertionError, KeyError, ValueError, zipfile.BadZipFile):
        return
    raise AssertionError("invalid release accepted")

with tempfile.TemporaryDirectory() as d:
    p=Path(d)
    old=candidate("1.1.4");new=candidate("1.1.5")
    mirror.publish(p,reader(old))
    before=(p/mirror.MANIFEST).read_bytes()
    broken=dict(new);broken["ReaderX-Suite-1.1.5.zip"]=b"truncated"
    rejected(lambda: mirror.publish(p,reader(broken)))
    assert (p/mirror.MANIFEST).read_bytes()==before
    assert not (p/"ReaderX-Suite-1.1.5.zip").exists()
    print("PASS invalid archive retains last good manifest")
    mirror.publish(p,reader(new))
    assert (p/mirror.MANIFEST).read_bytes()==new[mirror.MANIFEST]
    assert (p/"ReaderX-Suite-1.1.4.zip").read_bytes()==old["ReaderX-Suite-1.1.4.zip"]
    assert (p/"ReaderX-Suite-1.1.5.zip").read_bytes()==new["ReaderX-Suite-1.1.5.zip"]
    print("PASS atomic publication and retained previous ZIP")
    rejected(lambda: mirror.publish(p,reader(old)))
    changed=json.loads(new[mirror.MANIFEST]);changed["sha256"]="0"*64
    rejected(lambda: mirror.publish(p,reader({mirror.MANIFEST:json.dumps(changed).encode()})))
    assert (p/mirror.MANIFEST).read_bytes()==new[mirror.MANIFEST]
    print("PASS downgrade and same-version mutation refused")
    bad=json.loads(new[mirror.MANIFEST]);bad["file"]="../secret"
    rejected(lambda: mirror.validate(json.dumps(bad).encode()))
    print("PASS untrusted file paths rejected")
    mirror.publish(p,reader({mirror.MANIFEST:new[mirror.MANIFEST]}))
    print("PASS idempotent verified refresh")
