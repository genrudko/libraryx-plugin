return function(plugin,base)
 local UI=require("ui/uimanager")
 local Event=require("ui/event")
 local Geom=require("ui/geometry")
 local Device=require("device")
 local f=assert(io.open(base.."/touch-baseline.log","w"))
 local function out(...) for j=1,select("#",...) do f:write(tostring(select(j,...))," ") end;f:write("\n");f:flush() end
 local ui=plugin.ui
 local zones=plugin.zones
 local index=0
 local function guard(fn) return function() local ok,err=xpcall(fn,debug.traceback);if not ok then out("FAIL",err);f:close();UI:quit(1) end end end
 local function later(t,fn) UI:scheduleIn(t,guard(fn)) end
 local function tap(i)
  local g=plugin:geometry()
  local pos=Geom:new{x=math.floor(((i-1)%3+.5)*g.w/3),y=math.floor((math.floor((i-1)/3)+.5)*g.h/3)}
  UI:sendEvent(Event:new("Gesture",{ges="tap",pos=pos,time=require("ui/time").now()}))
 end
 local function test()
  index=index+1
  if index>9 then
   zones.profile.short[5]=16
   tap(5)
   later(.3,function()
    out("middle panel with native tap enabled",UI:getTopmostVisibleWidget()~=ui)
    local top=UI:getTopmostVisibleWidget();if top~=ui then UI:close(top) end
    G_reader_settings:saveSetting("page_turns_disable_tap",true)
    later(.3,function()
      tap(5);later(.3,function()
       out("middle panel with native tap disabled",UI:getTopmostVisibleWidget()~=ui)
       G_reader_settings:delSetting("page_turns_disable_tap")
       f:close();UI:quit(0)
      end)
    end)
   end)
   return
  end
  local before=ui.rolling.current_page
  tap(index)
  later(.25,function()
   local after=ui.rolling.current_page
   out("tap zone",index,"before",before,"after",after,"delta",after-before,"top",UI:getTopmostVisibleWidget()==ui)
   local top=UI:getTopmostVisibleWidget();if top~=ui then UI:close(top) end
   test()
  end)
 end
 later(.8,function()
  out("enabled at load",zones.enabled,"native disable",G_reader_settings:isTrue("page_turns_disable_tap"))
  for i,z in ipairs(ui._ordered_touch_zones) do if z.def.ges=="tap" then out("order",i,z.def.id) end end
  G_reader_settings:delSetting("page_turns_disable_tap")
  zones.enabled=true;zones:ensurePriority();for i=1,9 do zones.profile.short[i]=1 end
  ui:handleEvent(Event:new("GotoPage",10))
  later(.4,test)
 end)
end
