#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
d=$(mktemp -d "$BASE/favorites-core.XXXXXX")
mkdir -p "$d/data/settings" "$d/old" "$d/new"
unzip -q "$R/artifacts/ReaderX-Suite-1.1.3.zip" -d "$d/old"
unzip -q "$R/artifacts/ReaderX-Suite-1.1.4.zip" -d "$d/new"
(cd "$K"; xvfb-run -a -s '-screen 0 1200x1600x24' env SDL_VIDEODRIVER=x11 KO_HOME="$d/data" RX_TEST_DIR="$d/data" RX_OLD_LX="$d/old" RX_TEST_ROOT="$d/new" ./luajit -l setupkoenv "$R/tests/test_entity_favorites.lua")
rm -rf "$K/plugins/readerx.koplugin" "$K/plugins/libraryx.koplugin" "$K/plugins/deluxe-sync.koplugin"
unzip -q "$R/artifacts/ReaderX-Suite-1.1.4.zip" -d "$K/plugins"
python3 - "$K/plugins/readerx.koplugin/main.lua" "$K/plugins/libraryx.koplugin/main.lua" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
p=Path(sys.argv[2]);s=p.read_text();i=s.index('function LibraryX:onShow()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("RX24_FILEMANAGER");if qa then dofile(qa.."/probe.lua")(self,qa,true) end\nend\n'+s[i:];p.write_text(s)
PY
for res in 600x800 1236x1648;do
 d=$(mktemp -d "$BASE/favorites-ui-$res.XXXXXX")
 mkdir -p "$d/config/koreader" "$d/cache" "$d/Books/QA" "$d/reports"
 w=${res%x*};h=${res#*x}
 cat >"$d/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="ru", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
EOF
 python3 "$R/tools/make_fixture.py" "$d/Books/fixture.fb2"
 cp "$R/tools/entity_favorites_ui_qa.lua" "$d/probe.lua"
 target="$d/Books/fixture.fb2";qvar=READERX_QA
 if [[ "$res" == 1236x1648 ]];then target="$d/Books";qvar=RX24_FILEMANAGER;fi
 echo "RUN $d"
 rc=0
 (cd "$K";timeout 55 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$d/config" XDG_CACHE_HOME="$d/cache" "$qvar=$d" ./luajit reader.lua "$target" >"$d/run.log" 2>&1) || rc=$?
 cat "$d/favorites-ui.log" 2>/dev/null || true
 if [[ "$rc" != 0 ]] || ! grep -q '^PASS TOTAL' "$d/favorites-ui.log";then tail -40 "$d/run.log";exit 1;fi
done
