#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
rm -rf "$K/plugins/readerx.koplugin" "$K/plugins/libraryx.koplugin" "$K/plugins/deluxe-sync.koplugin"
unzip -q "$R/artifacts/ReaderX-Suite-1.1.5.zip" -d "$K/plugins"
python3 - "$K/plugins/readerx.koplugin/main.lua" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
PY
for res in 600x800 1236x1648;do
 d=$(mktemp -d "$BASE/update-mirror-ui-$res.XXXXXX")
 mkdir -p "$d/config/koreader" "$d/cache" "$d/Books" "$d/reports"
 w=${res%x*};h=${res#*x}
 cat >"$d/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="ru", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
EOF
 python3 "$R/tools/make_fixture.py" "$d/Books/fixture.fb2"
 cp "$R/tools/update_mirror_ui_qa.lua" "$d/probe.lua"
 cp "$R/artifacts/suite-update.json" "$d/"
 echo "RUN $d"
 rc=0
 (cd "$K";timeout 50 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$d/config" XDG_CACHE_HOME="$d/cache" READERX_QA="$d" ./luajit reader.lua "$d/Books/fixture.fb2" >"$d/run.log" 2>&1) || rc=$?
 cat "$d/update-mirror-ui.log" 2>/dev/null || true
 if [[ "$rc" != 0 ]] || ! grep -q '^PASS TOTAL' "$d/update-mirror-ui.log";then tail -40 "$d/run.log";exit 1;fi
done
