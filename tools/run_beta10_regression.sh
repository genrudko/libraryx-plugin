#!/bin/bash
set -eo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
STANDS=${READERX_QA_PARENT:-/home/admin/work}
DELUXE=${READERX_DELUXE_SOURCE:-/home/admin/work/readerx-deluxe-source/deluxe-sync.koplugin}
OUT="$R/evidence/beta10-regression.txt"
: >"$OUT"
stage() {
 local res="$1" X="$STANDS/readerx-qa-$1"
 rm -rf "$X/koreader/plugins/readerx.koplugin" "$X/koreader/plugins/deluxe-sync.koplugin"
 cp -a "$R/readerx.koplugin" "$X/koreader/plugins/"
 python3 - "$X/koreader/plugins/readerx.koplugin/main.lua" <<'PY'
import sys
from pathlib import Path
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
PY
}
reset() {
 local res="$1" fixture="$2" X="$STANDS/readerx-qa-$1"
 local w=${res%x*} h=${res#*x}
 python3 "$fixture" "$X/Books/fixture.fb2"
 find "$X/Books" -type d -name '*.sdr' -prune -exec rm -rf {} +
 rm -f "$X/config/koreader/settings/crossreader-visual-styles.lua"
 rm -rf "$X/config/koreader/settings/deluxe-sync"
 cat >"$X/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="ru", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0 }
EOF
}
run_one() {
 local res="$1" suite="$2" log="$3" X="$STANDS/readerx-qa-$1"
 cp "$R/tools/$suite.lua" "$X/probe.lua"
 (cd "$X/koreader";timeout 55 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$X/config" XDG_CACHE_HOME="$X/cache" READERX_QA="$X" ./luajit reader.lua "$X/Books/fixture.fb2" >"$X/beta10-$suite-run.log" 2>&1) || { cat "$X/$log.log";tail -35 "$X/beta10-$suite-run.log";return 1;}
}
pair() {
 local suite="$1" log="$2" fixture="$3"
 pids=()
 for res in 600x800 1236x1648;do reset "$res" "$fixture";run_one "$res" "$suite" "$log" & pids+=("$!");done
 rc=0;for pid in "${pids[@]}";do wait "$pid" || rc=1;done
 if [[ "$rc" != 0 ]];then return 1;fi
 for res in 600x800 1236x1648;do { echo "$suite $res";cat "$STANDS/readerx-qa-$res/$log.log"; } | tee -a "$OUT";done
}
for res in 600x800 1236x1648;do stage "$res";done
git -C "$R" show fc1beec:tools/make_fixture.py >/tmp/rx-beta10-old-fixture.py
pair integrated_qa qa /tmp/rx-beta10-old-fixture.py
pair touch_chapters_qa touch-chapters "$R/tools/make_fixture.py"
pair zone_sizes_qa zone-sizes "$R/tools/make_fixture.py"
for res in 600x800 1236x1648;do run_one "$res" zone_sizes_restart_qa zone-sizes-restart;{ echo "zone_sizes_restart_qa $res";cat "$STANDS/readerx-qa-$res/zone-sizes-restart.log"; } | tee -a "$OUT";done
pair field_fixes_qa field-fixes "$R/tools/make_fixture.py"
pair quick_panel_qa quick-panel-qa "$R/tools/make_fixture.py"
pair quick_custom_qa quick-custom "$R/tools/make_fixture.py"
pair quick_actions_qa quick-actions "$R/tools/make_fixture.py"
# Network qualification with genuine original client + isolated local HTTP fixture.
for res in 600x800 1236x1648;do
 X="$STANDS/readerx-qa-$res"
 cp -a "$DELUXE" "$X/koreader/plugins/"
 cp "$R/localization/deluxe-sync-0.2.0.7/deluxe-sync.koplugin/i18n/ru.json" "$X/koreader/plugins/deluxe-sync.koplugin/i18n/"
 python3 - "$X/koreader/plugins/deluxe-sync.koplugin/ProgressLifecycleController.lua" <<'PY'
import sys
from pathlib import Path
p=Path(sys.argv[1]);s=p.read_text().replace('function ProgressLifecycleController:scheduleAutomaticUpdateCheck()','function ProgressLifecycleController:scheduleAutomaticUpdateCheck()\n    if os.getenv("READERX_QA") then return end',1);p.write_text(s)
PY
done
echo ok >/tmp/readerx-sync-fixture-mode
python3 "$R/tools/deluxe_sync_fixture.py" /tmp/readerx-sync-fixture-mode 18879 >/tmp/rx-beta10-fixture.log 2>&1 &
srv=$!
trap 'kill "$srv" 2>/dev/null || true' EXIT
sleep .2
for spec in 'sync_control_qa sync-control' 'deluxe_sync_qa deluxe-sync-qa' 'quiet_sync_qa quiet-sync';do
 read -r suite log <<<"$spec"
 for res in 600x800 1236x1648;do
  reset "$res" "$R/tools/make_fixture.py";echo ok >/tmp/readerx-sync-fixture-mode
  run_one "$res" "$suite" "$log"
  { echo "$suite $res";cat "$STANDS/readerx-qa-$res/$log.log"; } | tee -a "$OUT"
 done
done
