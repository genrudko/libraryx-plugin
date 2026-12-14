-- Real Android input via adb input swipe, not injected Lua Gesture events.
local UI=require("ui/uimanager")
local Net=require("ui/network/manager")
local P=require("ui/widget/container/widgetcontainer"):extend{name="readerx-android-qa"}
function P:onReaderReady()
 UI:scheduleIn(2,function()
 local r=assert(self.ui.readerx)
 local function log(...)local f=assert(io.open("/sdcard/rx19-input.log","a"));local a={...};for i=1,#a do a[i]=tostring(a[i])end;f:write(table.concat(a," "),"\n");f:close()end
 local g=r:geometry()
 assert(r.active and r.android_bridge.bridgeStatus().authorized)
 log("GEOM",g.w,g.h,g.footer,g.text_y,g.bottom_edge,g.h-g.footer+g.ruler_y,g.h-g.bottom_edge-3)
 for i,z in ipairs(r.ui._ordered_touch_zones) do if z.def.ges:find("hold") then log("ORDER",i,z.def.id,z.def.ges) end end
 local orig=r.ui.onGesture
 r.ui.onGesture=function(owner,ev)log("GESTURE",ev.ges,ev.pos and ev.pos.x,ev.pos and ev.pos.y);return orig(owner,ev)end
 local old=r.footerGesture
 r.footerGesture=function(owner,kind,ev)log("FOOTER",kind,ev and ev.pos and ev.pos.y);return old(owner,kind,ev)end
 local light=r.showLightDialog
 r.showLightDialog=function(self)log("LIGHT");return true end
 -- Reproduce cached-off indication with actual connected Wi-Fi. Force the
 -- cache to stay false and exercise the real bridge through quick action.
 Net.getWifiState=function()return false end
 Net.getConnectionState=function()return false end
 local function wait(fn,done,n)
  UI:scheduleIn(.5,function()
    if fn() then done() elseif n<50 then wait(fn,done,n+1) else log("FAIL radio transition") end
  end)
 end
 local function on()
  r.zones:_dispatch("wifi_toggle")
  wait(function()return r.android_bridge.wifiConnected() end,function()
   assert(r:wifiState()=="wifi_on");log("PASS connected icon despite stale native cache")
   log("READY")
  end,0)
 end
 if r.android_bridge.wifiEnabled() then
  r.zones:_dispatch("wifi_toggle")
  wait(function()return r.android_bridge.wifiEnabled()==false end,function()
   assert(r:wifiState()=="wifi_off");log("PASS off icon after actual radio off");on()
  end,0)
 else on() end
 end)
end
return P
