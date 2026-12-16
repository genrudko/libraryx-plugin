#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
test -f "$K/reader.lua"
rm -rf "$K/plugins/readerx.koplugin" "$K/plugins/libraryx.koplugin" "$K/plugins/deluxe-sync.koplugin"
unzip -q "$R/artifacts/ReaderX-Suite-beta.25.zip" -d "$K/plugins"
python3 - "$K/plugins/readerx.koplugin/main.lua" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
PY
run(){
 local res="$1" case="$2" lang="$3"
 local dir=$(mktemp -d "$BASE/beta25-menu-$res-$case.XXXXXX")
 mkdir -p "$dir/config/koreader/settings" "$dir/cache" "$dir/Books" "$dir/reports"
 local w="${res%x*}" h="${res#*x}"
 cat >"$dir/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="$lang", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
EOF
 case "$case" in
 explicit) echo 'return { tools = { "text_editor", "readerx", "profiles", "more_tools" } }' >"$dir/config/koreader/settings/reader_menu_order.lua";;
 disabled) echo 'return { ["KOMenu:disabled"] = { "readerx" } }' >"$dir/config/koreader/settings/reader_menu_order.lua";;
 custom) echo 'return { tools = { "text_editor", "profiles", "more_tools" } }' >"$dir/config/koreader/settings/reader_menu_order.lua";;
 esac
 python3 "$R/tools/make_fixture.py" "$dir/Books/fixture.fb2"
 cp "$R/tools/beta25_menu_qa.lua" "$dir/probe.lua"
 echo "RUN $dir"
 local rc=0
 (cd "$K";timeout 40 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" READERX_QA="$dir" RX25_CASE="$case" ./luajit reader.lua "$dir/Books/fixture.fb2" >"$dir/run.log" 2>&1) || rc=$?
 cat "$dir/menu25.log" 2>/dev/null || true
 if [[ "$rc" != 0 ]];then tail -40 "$dir/run.log";return "$rc";fi
}
run 600x800 default ru
run 1236x1648 default ru
run 800x600 default en
run 600x800 custom ru
run 600x800 explicit ru
run 600x800 disabled ru
