#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=$(mktemp -d /home/admin/work/readerx-suite-1.1/identity-run.XXXXXX)
mkdir -p "$BASE/shared" "$BASE/reports"
cp -a --reflink=auto /home/admin/work/readerx-qa-1236x1648/koreader "$BASE/koreader"
K="$BASE/koreader"
# Only the disposable QA clone is altered.
rm -rf "$K/plugins/readerx.koplugin" "$K/plugins/libraryx.koplugin" "$K/plugins/deluxe-sync.koplugin"
find "$K/plugins" -maxdepth 1 -type d -name 'crossreader*.koplugin' -exec rm -rf {} +
unzip -q "$R/artifacts/ReaderX-Suite-beta.22.zip" -d "$K/plugins"
python3 - "$K/plugins/readerx.koplugin/main.lua" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text()
needle='function R:onChangeViewMode()'
i=s.index(needle)
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:]
p.write_text(s)
PY
cp "$R/tools/suite11_identity_qa.lua" "$BASE/probe.lua"
echo ok >"$BASE/shared/mode"
python3 "$R/tools/device_identity_fixture.py" "$BASE/shared" 18881 >"$BASE/shared/http.log" 2>&1 &
srv=$!
trap 'kill "$srv" 2>/dev/null || true' EXIT
sleep .2
for phase in A B B-restart; do
 profile=${phase%-restart}
 dir="$BASE/$profile"
 mkdir -p "$dir/config/koreader" "$dir/cache" "$dir/Books"
 if [[ "$phase" != *-restart ]]; then
  w=1236;h=1648
  if [[ "$phase" == B ]];then w=600;h=800;fi
  cat >"$dir/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="ru", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
EOF
  python3 "$R/tools/make_fixture.py" "$dir/Books/fixture.fb2"
 fi
 # KOReader uses the same book content but independent persistent profiles.
 (cd "$K";timeout 95 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" READERX_QA="$BASE" RX21_PHASE="$phase" RX21_SHARED="$BASE/shared" ./luajit reader.lua "$dir/Books/fixture.fb2" >"$BASE/$phase.run.log" 2>&1) || { cat "$BASE/device-identity-$phase.log" 2>/dev/null;tail -45 "$BASE/$phase.run.log";exit 1;}
 cat "$BASE/device-identity-$phase.log"
done
python3 - "$BASE/shared" <<'PY'
from pathlib import Path
import json,sys
p=Path(sys.argv[1]);req=[json.loads(l) for l in (p/'requests.jsonl').read_text().splitlines()]
rows=json.loads((p/'records.json').read_text())
assert len({r['document'] for r in rows})==1
assert len({r['device_id'] for r in rows})==3
assert {r['device'] for r in rows}=={'Kindle PW5','Onyx Edison'}
assert len(req)>=6 and all(r['device'] in {'Kindle PW5','Onyx Edison'} for r in req)
assert any('metadata' in r for r in req)
print('PASS HTTP fixture independently verified',len(req),'writes and',len(rows),'distinct per-device records for identical book')
PY
