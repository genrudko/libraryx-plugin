#!/bin/bash
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
BASE=/home/admin/work/readerx-suite-1.1/qa
K="$BASE/koreader"
test -f "$K/reader.lua"
rm -rf "$K/plugins/readerx.koplugin" "$K/plugins/libraryx.koplugin" "$K/plugins/deluxe-sync.koplugin"
unzip -q "$R/artifacts/ReaderX-Suite-1.1.3.zip" -d "$K/plugins"
# QA only: exercise the exact isolated-worker branch on the SDL reader.
python3 - "$K/plugins/readerx.koplugin/readerxcloudui.lua" <<'PYQA'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text()
a='local fresh=require("device"):isKindle()'
assert s.count(a)==1
p.write_text(s.replace(a,'local fresh=true'))
PYQA
python3 - "$K/plugins/readerx.koplugin/main.lua" "$K/plugins/libraryx.koplugin/main.lua" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
p=Path(sys.argv[2]);s=p.read_text();i=s.index('function LibraryX:onShow()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("RX24_FILEMANAGER");if qa then dofile(qa.."/probe.lua")(self,qa,true) end\nend\n'+s[i:];p.write_text(s)
PY
run(){
 local test="$1" res="$2" mode="$3" lang="$4"
 local dir=$(mktemp -d "$BASE/cloud113-$test-$res-$mode.XXXXXX")
 mkdir -p "$dir/config/koreader" "$dir/cache" "$dir/Books" "$dir/reports"
 local w="${res%x*}" h="${res#*x}"
 cat >"$dir/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="$lang", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
EOF
 python3 "$R/tools/make_fixture.py" "$dir/Books/fixture.fb2"
 local log srv="" dav=""
 case "$test" in
 remote)
  cp "$R/tools/remote_library_ui_qa.lua" "$dir/probe.lua";log=remote-ui.log
  mkdir -p "$dir/remote/Series & Books"
  python3 "$R/tools/make_fixture.py" "$dir/remote/Series & Books/First Book.fb2"
  python3 "$R/tools/make_fixture.py" "$dir/remote/Second Book.fb2"
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj '/CN=localhost.localdomain' -addext 'subjectAltName=DNS:localhost.localdomain' -keyout "$dir/key.pem" -out "$dir/ca.pem" >/dev/null 2>&1
  python3 "$R/tools/remote_library_fixture.py" "$dir/remote" "$dir/ca.pem" "$dir/key.pem" "$dir/port" >"$dir/server.log" 2>&1 & srv=$!
  for _ in {1..50};do [[ -s "$dir/port" ]] && break;sleep .1;done
  dav="https://localhost.localdomain:$(cat "$dir/port")/Books/";;
 compat)
  cp "$R/tools/beta26_sync_opds_qa.lua" "$dir/probe.lua";log=compat.log
  python3 "$R/tools/crosspoint_library_fixture.py" "$dir/port" >"$dir/server.log" 2>&1 & srv=$!
  for _ in {1..50};do [[ -s "$dir/port" ]] && break;sleep .1;done
  dav="http://127.0.0.1:$(cat "$dir/port")";;
 sync)
  cp "$R/tools/beta24_sync_qa.lua" "$dir/probe.lua";log=sync24.log
  python3 "$R/tools/farthest_sync_fixture.py" "$dir" >"$dir/server.log" 2>&1 & srv=$!
  for _ in {1..50};do [[ -s "$dir/sync-ports" ]] && break;sleep .1;done;;
 cloud|unavailable|plain)
  if [[ "$test" == plain ]];then cp "$R/tools/cloud113_ui_qa.lua" "$dir/probe.lua";log=cloud111-ui.log;elif [[ "$test" == unavailable ]];then cp "$R/tools/beta27_crypto_unavailable_qa.lua" "$dir/probe.lua";log=crypto-ui.log;else cp "$R/tools/beta26_cloud_ui_qa.lua" "$dir/probe.lua";log=cloud-ui.log;fi
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj '/CN=localhost.localdomain' -addext 'subjectAltName=DNS:localhost.localdomain' -keyout "$dir/key.pem" -out "$dir/ca.pem" >/dev/null 2>&1
  # Fresh LuaJIT process uses the CA file in this isolated installation.
  cp "$dir/ca.pem" "$K/plugins/readerx.koplugin/certs/ca-bundle.crt"
  python3 "$R/tools/cloud_webdav_progress_fixture.py" "$dir/remote" "$dir/ca.pem" "$dir/key.pem" "$dir/port" >"$dir/server.log" 2>&1 & srv=$!
  for _ in {1..50};do [[ -s "$dir/port" ]] && break;sleep .1;done
  dav="https://localhost.localdomain:$(cat "$dir/port")/backups/";;
 esac
 local target="$dir/Books/fixture.fb2" qvar=READERX_QA
 if [[ "$mode" == fm ]];then target="$dir/Books";qvar=RX24_FILEMANAGER;fi
 echo "RUN $dir"
 local rc=0
 (cd "$K";timeout 100 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" "$qvar=$dir" RX24_DAV="$dav" RX_REMOTE_DAV="$dav" RX_REMOTE_CA="$dir/ca.pem" ./luajit reader.lua "$target" >"$dir/run.log" 2>&1) || rc=$?
 if [[ -n "$srv" ]];then kill "$srv" 2>/dev/null || true;fi
 cat "$dir/$log" 2>/dev/null || true
 if [[ "$rc" != 0 ]];then tail -40 "$dir/run.log";return "$rc";fi
}
if [[ "${1:-}" == matrix ]];then
 run cloud 600x800 reader ru
 run cloud 1236x1648 fm ru
 run plain 600x800 reader ru
 run plain 1236x1648 fm ru
 run compat 600x800 reader ru
 run remote 600x800 reader ru
 run remote 1236x1648 reader ru
else
 run "$@"
fi
