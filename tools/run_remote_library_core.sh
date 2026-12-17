#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
d=$(mktemp -d "$BASE/stable-remote-core.XXXXXX")
mkdir -p "$d/remote/Series & Books" "$d/data/settings" "$d/package"
python3 "$R/tools/make_fixture.py" "$d/remote/Series & Books/First Book.fb2"
python3 "$R/tools/make_fixture.py" "$d/remote/Second Book.fb2"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj '/CN=localhost.localdomain' -addext 'subjectAltName=DNS:localhost.localdomain' -keyout "$d/key.pem" -out "$d/ca.pem" >/dev/null 2>&1
python3 "$R/tools/remote_library_fixture.py" "$d/remote" "$d/ca.pem" "$d/key.pem" "$d/port" >"$d/server.log" 2>&1 & srv=$!
trap 'kill "$srv" 2>/dev/null || true' EXIT
for i in $(seq 1 50);do test -s "$d/port" && break;sleep .1;done
unzip -q "$R/artifacts/${1:-ReaderX-Suite-1.1.0.zip}" -d "$d/package"
printf 'RUN %s\n' "$d"
cd "$K"
xvfb-run -a -s "-screen 0 1200x1600x24" env SDL_VIDEODRIVER=x11 KO_HOME="$d/data" RX_SCHEMA_VERSION="${2:-6}" RX_TEST_ROOT="$d/package" RX_TEST_DIR="$d/data" RX_CA="$d/ca.pem" RX_DAV="https://localhost.localdomain:$(cat "$d/port")/Books/" ./luajit -l setupkoenv "$R/tests/test_remote_library.lua"
