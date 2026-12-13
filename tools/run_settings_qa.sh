#!/bin/bash
set -eo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
STANDS=${READERX_QA_PARENT:-/home/admin/work}
DELUXE=${READERX_DELUXE_SOURCE:-/home/admin/work/readerx-deluxe-source/deluxe-sync.koplugin}
OUT="$R/evidence/beta10-settings-matrix.txt"
: >"$OUT"
stage() {
 local res="$1" X="$STANDS/readerx-qa-$1"
 test -f "$X/koreader/reader.lua"
 rm -rf "$X/koreader/plugins/readerx.koplugin" "$X/koreader/plugins/deluxe-sync.koplugin"
 cp -a "$R/readerx.koplugin" "$X/koreader/plugins/"
 cp -a "$DELUXE" "$X/koreader/plugins/"
 cp "$R/localization/deluxe-sync-0.2.0.7/deluxe-sync.koplugin/i18n/ru.json" "$X/koreader/plugins/deluxe-sync.koplugin/i18n/"
 python3 - "$X/koreader/plugins/readerx.koplugin/main.lua" "$X/koreader/plugins/deluxe-sync.koplugin/ProgressLifecycleController.lua" <<'PY'
import sys
from pathlib import Path
p=Path(sys.argv[1]);s=p.read_text();i=s.index('function R:onChangeViewMode()')
s=s[:i].rstrip().removesuffix('end').rstrip()+'\n    local qa=os.getenv("READERX_QA");if qa then dofile(qa.."/probe.lua")(self,qa) end\nend\n'+s[i:];p.write_text(s)
p=Path(sys.argv[2]);s=p.read_text().replace('function ProgressLifecycleController:scheduleAutomaticUpdateCheck()','function ProgressLifecycleController:scheduleAutomaticUpdateCheck()\n    if os.getenv("READERX_QA") then return end',1);p.write_text(s)
PY
}
run() {
 local res="$1" lang="$2" orientation="$3" X="$STANDS/readerx-qa-$1"
 local w=${res%x*} h=${res#*x}
 if [[ "$orientation" == landscape ]];then local tmp=$w;w=$h;h=$tmp;fi
 local dest="$X/reports/beta10-settings-$lang-$orientation"
 mkdir -p "$dest"
 rm -rf "$X/config/koreader/settings/deluxe-sync" "$X/config/koreader/settings/crossreader-profile-archives"
 rm -f "$X/config/koreader/settings/crossreader-visual-styles.lua"
 python3 "$R/tools/make_fixture.py" "$X/Books/fixture.fb2"
 find "$X/Books" -type d -name '*.sdr' -prune -exec rm -rf {} +
 cat >"$X/config/koreader/settings.reader.lua" <<EOF
return { ["language"]="$lang", ["color_rendering"]=false, ["readerx_enabled"]=true, ["sdl_window"]={width=$w,height=$h}, ["copt_status_line"]=0, ["copt_view_mode"]=0, ["flash_ui"]=false }
EOF
 cp "$R/tools/settings_center_qa.lua" "$X/probe.lua"
 (cd "$X/koreader";timeout 95 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$X/config" XDG_CACHE_HOME="$X/cache" READERX_QA="$X" ./luajit reader.lua "$X/Books/fixture.fb2" >"$dest/run.log" 2>&1) || { cat "$X/settings-center.log";tail -20 "$dest/run.log";return 1;}
 cp "$X/settings-center.log" "$dest/"
 cp "$X/reports"/beta10-{root,sync,text,zones,zone_sizes,spacing,style,quick,quick_appearance,profiles,page-preview}.png "$dest/"
 cp "$R/tools/settings_center_restart_qa.lua" "$X/probe.lua"
 (cd "$X/koreader";timeout 30 xvfb-run -a -s '-screen 0 1900x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$X/config" XDG_CACHE_HOME="$X/cache" READERX_QA="$X" ./luajit reader.lua "$X/Books/fixture.fb2" >"$dest/restart-run.log" 2>&1) || { cat "$X/settings-center-restart.log";tail -20 "$dest/restart-run.log";return 1;}
 cp "$X/settings-center-restart.log" "$dest/"
}
for res in 600x800 1236x1648;do stage "$res";done
for lang in ru en;do for orientation in portrait landscape;do
 pids=()
 for res in 600x800 1236x1648;do run "$res" "$lang" "$orientation" & pids+=("$!");done
 rc=0;for pid in "${pids[@]}";do wait "$pid" || rc=1;done
 if [[ "$rc" != 0 ]];then exit 1;fi
 for res in 600x800 1236x1648;do
  dest="$STANDS/readerx-qa-$res/reports/beta10-settings-$lang-$orientation"
  { echo "$res $lang $orientation";cat "$dest/settings-center.log" "$dest/settings-center-restart.log"; } | tee -a "$OUT"
 done
done;done
