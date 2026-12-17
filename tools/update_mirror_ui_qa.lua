return function(r,base)
 local UI=require("ui/uimanager");local Net=require("ui/network/manager");local U=require("readerxupdater")
 local log=assert(io.open(base.."/update-mirror-ui.log","w"))
 local function pass(msg)log:write("PASS "..msg.."\n");log:flush()end
 local function row(v,id)
  for _,x in ipairs(v.model.rows)do if x.id==id then return x end end
  error("missing row "..id)
 end
 local function choose(v,id)
  row(v,"update_channel").action();assert(v:frame().route=="choice")
  row(v,"choice:"..id).action();assert(v:frame().route=="updates")
 end
 local function top()return UI:getTopmostVisibleWidget()end
 UI:scheduleIn(1,function()
  local ok,err=xpcall(function()
   for _=1,8 do if top()==r.ui then break end;UI:close(top())end
   assert(r:openSettings("updates"));local v=r.settings_controller.view
   assert(v:frame().route=="updates" and U.channel()=="auto")
   assert(row(v,"update_channel").desc:find("GitHub",1,true))
   U.VERSION="1.1.3"
   local f=assert(io.open(base.."/suite-update.json","rb"));local manifest=f:read("*a");f:close()
   local requests={}
   Net.isConnected=function()return true end
   Net.isOnline=function()error("updater must not depend on global WAN probe")end
   local fail_vps=false
   U.request=function(url,sink)
    local id=url:find("raw.githubusercontent.com",1,true) and "github" or "vps"
    requests[#requests+1]=id
    if id=="github" or fail_vps then sink("{");error("closed")end
    sink(manifest);sink(nil)
   end
   row(v,"check_update").action()
   assert(table.concat(requests,",")=="github,vps")
   assert(row(v,"available").desc:find("VigilaNTe",1,true))
   assert(row(v,"install_update").enabled~=false)
   pass("automatic checks both feeds despite failed generic WAN probe, actual source shown")
   choose(v,"vps");assert(U.channel()=="vps" and G_reader_settings:readSetting("readerx_update_channel")=="vps")
   assert(not r.settings_controller.suite_release)
   requests={};row(v,"check_update").action()
   assert(table.concat(requests,",")=="vps" and r.settings_controller.suite_source=="vps")
   pass("explicit VPS selection persists; GitHub not contacted")
   require("device").screen:shot(base.."/reports/vps-update.png")
   fail_vps=true;requests={};row(v,"check_update").action()
   assert(table.concat(requests,",")=="vps" and not r.settings_controller.suite_release)
   assert(top().text and top().text:find("VigilaNTe",1,true));UI:close(top())
   pass("failed recheck clears old release and identifies failed channel")
   choose(v,"github");assert(U.channel()=="github")
   requests={};row(v,"check_update").action()
   assert(table.concat(requests,",")=="github" and not r.settings_controller.suite_release)
   pass("GitHub-only mode also respects explicit source")
  end,debug.traceback)
  if not ok then log:write("FAIL "..tostring(err).."\n");log:close();UI:quit(1)
  else log:write("PASS TOTAL 4\n");log:close();UI:quit(0)end
 end)
end
