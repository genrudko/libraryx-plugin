#!/bin/bash
set -e
for res in 600x800 1236x1648;do
 X="/home/admin/work/readerx-qa-$res"
 (cd "$X/koreader";timeout 40 xvfb-run -a -s '-screen 0 1600x1900x24' env SDL_VIDEODRIVER=x11 KO_MULTIUSER=1 LC_ALL=en_US.UTF-8 XDG_CONFIG_HOME="$X/config" XDG_CACHE_HOME="$X/cache" READERX_QA="$X" ./luajit reader.lua "$X/Books/fixture.fb2" >"$X/run.log" 2>&1) || { cat "$X/qa.log";tail -35 "$X/run.log";exit 1;}
 echo "$res";cat "$X/qa.log"
done
