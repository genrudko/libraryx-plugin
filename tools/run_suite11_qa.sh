#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
mkdir -p "$BASE"
if [[ ! -e "$K/reader.lua" ]]; then cp -a --reflink=auto /home/admin/work/readerx-qa-1236x1648/koreader "$K";fi
rm -rf "$K/plugins/readerx.koplugin" "$K/plugins/libraryx.koplugin" "$K/plugins/deluxe-sync.koplugin"
find "$K/plugins" -maxdepth 1 -type d -name 'crossreader*.koplugin' -exec rm -rf {} +
unzip -q "$R/artifacts/ReaderX-Suite-beta.22.zip" -d "$K/plugins"
python3 - "$K/plugins/readerx.koplugin/main.lua" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
PY
for res in "${@:-600x800}"; do
 dir=$(mktemp -d "$BASE/run-$res.XXXXXX")
 mkdir -p "$dir/config/koreader" "$dir/cache" "$dir/Books" "$dir/reports"
 w=${res%x*};h=${res#*x}
 cat >"$dir/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="ru", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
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
 cp "$R/tools/suite11_qa.lua" "$dir/probe.lua"
 python3 "$R/tools/make_fixture.py" "$dir/network.fb2"
 python3 "$R/tools/suite11_opds_fixture.py" "$dir/network.fb2" "$dir/opds-port" >"$dir/opds.log" 2>&1 &
 srv=$!
 trap 'kill "$srv" 2>/dev/null || true' EXIT
 for try in {1..50};do [[ -s "$dir/opds-port" ]] && break;sleep .1;done
 test -s "$dir/opds-port"

 echo "RUN $dir"
 (cd "$K"; timeout 90 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" READERX_QA="$dir" RX11_BOOKS="$dir/Books" RX11_OPDS="http://127.0.0.1:$(cat "$dir/opds-port")" ./luajit reader.lua "$dir/Books/fixture.fb2" >"$dir/run.log" 2>&1) || { kill "$srv" 2>/dev/null || true
 trap - EXIT
 cat "$dir/suite11.log" 2>/dev/null || true; tail -50 "$dir/run.log";exit 1;}
 kill "$srv" 2>/dev/null || true
 trap - EXIT
 cat "$dir/suite11.log"
done
