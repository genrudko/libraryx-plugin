#!/usr/bin/env python3
"""Mirror the public stable Suite feed. Publish only verified immutable ZIPs;
replace the manifest last. Never read or serve a user's library or backups."""
import argparse
import fcntl
import hashlib
import io
import json
import os
from pathlib import Path
import re
import stat
import secrets
import tempfile
import urllib.request
import zipfile

BASE = "https://raw.githubusercontent.com/genrudko/libraryx-plugin/readerx-suite-updates/artifacts/"
MANIFEST = "suite-update.json"
MAX_MANIFEST = 16384
MAX_ZIP = 32 * 1024 * 1024
MODULES = {"readerx.koplugin", "libraryx.koplugin", "deluxe-sync.koplugin"}


def validate(raw):
    assert 0 < len(raw) <= MAX_MANIFEST, "manifest size"
    m = json.loads(raw)
    assert isinstance(m, dict) and type(m.get("schema")) is int and m["schema"] == 1
    v = m.get("version")
    assert isinstance(v, str) and re.fullmatch(r"[0-9]{1,7}\.[0-9]{1,7}\.[0-9]{1,7}", v), "stable versions only"
    assert all(int(x) <= 1000000 for x in v.split("."))
    assert m.get("file") == f"ReaderX-Suite-{v}.zip", "unexpected filename"
    assert type(m.get("size")) is int and 0 < m["size"] <= MAX_ZIP
    assert isinstance(m.get("sha256"), str) and re.fullmatch(r"[0-9a-f]{64}", m["sha256"])
    assert m.get("notes") is None or isinstance(m["notes"], str) and len(m["notes"].encode()) <= 4000
    return m


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def fetch(name, limit):
    assert name == MANIFEST or re.fullmatch(r"ReaderX-Suite-[0-9]+\.[0-9]+\.[0-9]+\.zip", name)
    url = BASE + name + ("?check=" + secrets.token_hex(8) if name == MANIFEST else "")
    req = urllib.request.Request(url, headers={
        "User-Agent": "ReaderX-Suite-Mirror/1", "Accept-Encoding": "identity", "Cache-Control": "no-cache"
    })
    # Explicit public source, normal system CA verification, no redirects.
    with urllib.request.build_opener(NoRedirect()).open(req, timeout=20) as res:
        assert res.status == 200 and res.geturl() == url
        data = res.read(limit + 1)
    assert 0 < len(data) <= limit, "response exceeds limit"
    return data


def local_reader(directory):
    def read(name, limit):
        with (directory / name).open("rb") as f:
            data = f.read(limit + 1)
        assert 0 < len(data) <= limit, "local input exceeds limit"
        return data
    return read


def check_zip(data, m):
    assert len(data) == m["size"] and hashlib.sha256(data).hexdigest() == m["sha256"], "ZIP SHA-256/size mismatch"
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        entries = z.infolist()
        assert 0 < len(entries) <= 5000 and sum(x.file_size for x in entries) <= 64 * 1024 * 1024
        seen = set()
        for e in entries:
            parts = e.filename.split("/")
            assert len(parts) >= 2 and parts[0] in MODULES and all(x and x not in {".", ".."} for x in parts)
            assert not e.is_dir() and "\\" not in e.filename and ":" not in e.filename
            assert not stat.S_ISLNK(e.external_attr >> 16) and e.filename.lower() not in seen
            seen.add(e.filename.lower())
        for module in MODULES:
            assert f"{module}/main.lua" in z.namelist() and f"{module}/_meta.lua" in z.namelist()
        assert "deluxe-sync.koplugin/i18n/ru.json" in z.namelist()
        assert re.search(rb'version\s*=\s*"([^"]+)"', z.read("readerx.koplugin/_meta.lua")).group(1).decode() == m["version"]
        assert z.testzip() is None, "ZIP CRC mismatch"


def atomic(path, data):
    fd, name = tempfile.mkstemp(prefix=".incoming-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as out:
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
            os.fchmod(out.fileno(), 0o644)
        os.replace(name, path)
        dfd = os.open(path.parent, os.O_DIRECTORY)
        try:
            os.fsync(dfd)
        finally:
            os.close(dfd)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def publish(directory, read=fetch):
    assert directory.is_dir() and not directory.is_symlink()
    with (directory / ".publish.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        raw = read(MANIFEST, MAX_MANIFEST)
        m = validate(raw)
        current = directory / MANIFEST
        if current.exists():
            old = validate(current.read_bytes())
            assert tuple(map(int, m["version"].split("."))) >= tuple(map(int, old["version"].split("."))), "refusing mirror downgrade"
            if old["version"] == m["version"]:
                assert old["sha256"] == m["sha256"] and old["size"] == m["size"], "same version changed"
        archive = directory / m["file"]
        if archive.exists():
            # Immutable filenames: never overwrite with different bytes.
            check_zip(archive.read_bytes(), m)
        else:
            data = read(m["file"], m["size"])
            check_zip(data, m)
            atomic(archive, data)
        if not current.exists() or current.read_bytes() != raw:
            atomic(current, raw)
        print(f"Verified mirror {m['version']}: {m['size']} bytes {m['sha256']}")
        return m


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=Path("/srv/readerx-updates"))
    parser.add_argument("--source-dir", type=Path, help="seed using an already qualified local release")
    args = parser.parse_args()
    publish(args.directory, local_reader(args.source_dir) if args.source_dir else fetch)


if __name__ == "__main__":
    main()
