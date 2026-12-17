#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
mode=$1
if [[ "$mode" == arm ]];then
 K=/home/admin/work/readerx-kindle-arm-qa/koreader
 Q=/home/admin/work/readerx-kindle-arm-qa/qemu-local.a5jVVa/unpacked/usr/bin/qemu-arm
else K="$BASE/koreader";Q=;fi
d=$(mktemp -d "$BASE/cloud111-$mode.XXXXXX")
mkdir -p "$d/module"
cp -a "$R/readerx.koplugin/." "$d/module/"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj '/CN=localhost.localdomain' -addext 'subjectAltName=DNS:localhost.localdomain' -keyout "$d/key.pem" -out "$d/ca.pem" >/dev/null 2>&1
cp "$d/ca.pem" "$d/module/certs/ca-bundle.crt"
python3 "$R/tools/cloud_webdav_fixture.py" "$d/remote" "$d/ca.pem" "$d/key.pem" "$d/port" >"$d/server.log" 2>&1 & srv=$!
trap 'kill "$srv" 2>/dev/null || true' EXIT
for i in $(seq 1 50);do test -s "$d/port" && break;sleep .1;done
printf 'RUN %s\n' "$d"
cd "$K"
export RX111_MODULE="$d/module" RX111_BASE="$d" RX24_DAV="https://localhost.localdomain:$(cat "$d/port")/backups/" RX111_QEMU="$Q"
if [[ "$mode" == arm ]];then
 env LD_LIBRARY_PATH=libs "$Q" -L /usr/arm-linux-gnueabi ./luajit -l setupkoenv "$R/tests/test_cloud_111.lua"
else
 unset RX111_QEMU
 env LD_LIBRARY_PATH=libs ./luajit -l setupkoenv "$R/tests/test_cloud_111.lua"
fi
