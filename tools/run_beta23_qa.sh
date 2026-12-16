#!/bin/bash
set -eo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
test -f "$K/reader.lua"
rm -rf "$K/plugins/readerx.koplugin" "$K/plugins/libraryx.koplugin" "$K/plugins/deluxe-sync.koplugin"
unzip -q "$R/artifacts/ReaderX-Suite-beta.23.zip" -d "$K/plugins"
python3 - "$K/plugins/readerx.koplugin/main.lua" "$K/plugins/libraryx.koplugin/main.lua" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
p=Path(sys.argv[2]);s=p.read_text()
needle='function LibraryX:onShow()'
i=s.index(needle)
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("RX23_FILEMANAGER");if qa then dofile(qa.."/probe.lua")(self,qa,true) end\nend\n'+s[i:];p.write_text(s)
PY
run(){
 local res="$1" test="$2" mode="${3:-reader}" lang="${4:-ru}"
 local dir=$(mktemp -d "$BASE/beta23-$test-$res-$mode.XXXXXX")
 mkdir -p "$dir/config/koreader" "$dir/cache" "$dir/Books" "$dir/reports"
 local w=${res%x*} h=${res#*x}
 cat >"$dir/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="$lang", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
EOF
 python3 "$R/tools/make_fixture.py" "$dir/Books/fixture.fb2"
 python3 - "$dir/Books" <<'PY'
from pathlib import Path
import sys
d=Path(sys.argv[1]);src=(d/'fixture.fb2').read_text()
for i in [1,2,3]:
 s=src.replace('</title-info>',f'<sequence name="QA Series" number="{i}"/></title-info>').replace('Дорога через долину',f'QA Book {i}').replace('readerx-fixture',f'readerx-fixture-{i}')
 (d/('fixture.fb2' if i==1 else f'book-{i}.fb2')).write_text(s)
PY
 local probe log srv= port=
 case "$test" in
 discovery) probe=settings_discovery_qa.lua;log=discovery.log;;
 center) probe=settings_center_qa.lua;log=settings-center.log;;
 library) probe=library_settings_suite_qa.lua;log=library-suite.log;;
 suite11) probe=suite11_qa.lua;log=suite11.log
  python3 "$R/tools/make_fixture.py" "$dir/network.fb2"
  python3 "$R/tools/suite11_opds_fixture.py" "$dir/network.fb2" "$dir/opds-port" >"$dir/opds.log" 2>&1 &
  srv=$!;for try in {1..50};do [[ -s "$dir/opds-port" ]] && break;sleep .1;done
  port=$(cat "$dir/opds-port");;
 esac
 cp "$R/tools/$probe" "$dir/probe.lua"
 local qvar=READERX_QA target="$dir/Books/fixture.fb2"
 if [[ "$mode" == fm ]];then qvar=RX23_FILEMANAGER;target="$dir/Books";fi
 echo "RUN $dir"
 local rc=0
 (cd "$K";timeout 100 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" "$qvar=$dir" RX11_BOOKS="$dir/Books" RX11_OPDS="http://127.0.0.1:$port" ./luajit reader.lua "$target" >"$dir/run.log" 2>&1) || rc=$?
 if [[ -n "$srv" ]];then kill "$srv" 2>/dev/null || true;fi
 cat "$dir/$log" 2>/dev/null || true
 if [[ "$rc" != 0 ]];then tail -35 "$dir/run.log";return "$rc";fi
}
if [[ "${1:-}" == matrix ]];then
 pids=()
 for spec in "1236x1648 discovery reader" "800x600 discovery reader" "1648x1236 discovery reader" "600x800 discovery fm" "1236x1648 discovery fm" "600x800 center reader" "1236x1648 library reader" "600x800 suite11 reader";do
  read -r -a args <<<"$spec"
  run "${args[@]}" & pids+=("$!")
 done
 rc=0;for pid in "${pids[@]}";do wait "$pid" || rc=1;done
 exit "$rc"
fi
run "$@"
