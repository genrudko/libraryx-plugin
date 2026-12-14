-- Runs in an actual Android KOReader via a separate test-only plugin.
local UI=require("ui/uimanager")
local Event=require("ui/event")
local P=require("ui/widget/container/widgetcontainer"):extend{name="readerx-android-qa"}
function P:onReaderReady()
 if self.ran then return end;self.ran=true
 local f=assert(io.open("/sdcard/readerx-android-suite-qa.log","w"))
 local function log(...)local a={...};for i=1,#a do a[i]=tostring(a[i]) end;f:write(table.concat(a," "),"\n");f:flush()end
 local failed=false
 local function step(fn)
  if failed then return end
  local ok,err=xpcall(fn,debug.traceback)
  if not ok then failed=true;log("FAIL",err);f:close() end
 end
 local function wait(fn,cont,n)
  UI:scheduleIn(.5,function()step(function()
   if fn() then cont() elseif n<120 then wait(fn,cont,n+1) else error("wait timeout")end
  end)end)
 end
 local function row(v,id)
  for _,x in ipairs(v.model.rows) do if x.id==id then return x end end
  error("missing row "..id)
 end
 UI:scheduleIn(2,function()step(function()
  local r=assert(self.ui.readerx);local p=assert(self.ui["deluxe-sync"]);assert(self.ui.libraryx)
  local A=assert(r.android_bridge);local b=assert(r.sync_bridge);local c=r.sync_control
  assert(A.bridgeStatus().authorized)
  p.store.data.servers={{id="rx-test",name="Android QA",url="http://10.0.2.2:18879",username="test-only",userkey="test-only",enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}}
  p.store.data.settings.auto_sync=false;p.store:flush()
  r:setSyncInterval(0);r:setEnergySyncMode("quiet")
  r:openSettings("text");local v=r.settings_controller.view
  row(v,"chapter_break").action();assert(v:frame().route=="chapter_break")
  row(v,"break:grouped").action();assert(r.styles.draft.heading.page_start=="grouped")
  r.styles:_revert();r.settings_controller:forceClose()
  r:openSettings("footer_actions");v=r.settings_controller.view
  for _,k in ipairs{"ruler_tap","ruler_hold","status_tap","status_hold"} do assert(row(v,k))end
  row(v,"status_hold").action();row(v,"choice:light").action()
  assert(r.footer_actions.status_hold=="light")
  r.settings_controller:forceClose()
  local count=0;local old=A.showLight;A.showLight=function()count=count+1;return true end
  r.zones:_dispatch("frontlight")
  local g=r:geometry()
  assert(r:footerGesture("hold",{pos={x=g.w/2,y=g.h-g.bottom_edge-1}}))
  assert(count==2,"shared light path");A.showLight=old
  log("PASS actual Android suite loads; chapter break shortcut, four footer controls and shared light dispatch")
  assert(r:canEnergySync(),"restored quiet mode disabled energy button")
  assert(A.setWifi(false))
  wait(function()return A.wifiEnabled()==false end,function()
   assert(r:energySync("push"),"push refused")
   wait(function()return not c.android_session and A.wifiEnabled()==false end,function()
    assert(b:allSent(p:getCurrentProgress()),"push not acknowledged")
    log("PASS real Android energy push: radio enabled, actual HTTP acknowledged, radio disabled")
    assert(r:energySync("pull"),"pull refused")
    wait(function()return not c.android_session and A.wifiEnabled()==false end,function()
     local received=false;for _,state in pairs(b.last)do if state.state=="received"then received=true end end
     assert(received,"no received progress")
     log("PASS real Android energy pull: radio enabled, actual HTTP received, radio disabled")
     assert(A.setWifi(true));log("PASS TOTAL 3");f:close()
    end,0)
   end,0)
  end,0)
 end)end)
end
return P
