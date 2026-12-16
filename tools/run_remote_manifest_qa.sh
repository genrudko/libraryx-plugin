#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
d=$(mktemp -d "$BASE/stable-manifest.XXXXXX")
mkdir -p "$d/data/settings" "$d/old" "$d/new"
unzip -q /tmp/rx-libraryx-stable.zip -d "$d/old"
unzip -q "$R/artifacts/ReaderX-Suite-1.1.0.zip" -d "$d/new"
printf 'RUN %s\n' "$d"
cd "$K"
xvfb-run -a -s '-screen 0 1200x1600x24' env SDL_VIDEODRIVER=x11 KO_HOME="$d/data" RX_TEST_DIR="$d/data" RX_OLD_LX="$d/old" RX_TEST_ROOT="$d/new" RX_MANIFEST=/srv/readerxinfra/dav/backups/libraryx-catalog.json ./luajit -l setupkoenv "$R/tests/test_remote_manifest.lua"
