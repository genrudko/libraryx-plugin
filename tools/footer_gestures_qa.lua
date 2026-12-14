return function(r,base)
 local UI=require("ui/uimanager");local Event=require("ui/event");local Geom=require("ui/geometry");local time=require("ui/time")
 local f=assert(io.open(base.."/footer-gestures.log","w"))
 UI:scheduleIn(1,function()
  local ok,err=xpcall(function()
   for i=1,6 do local w=UI:getTopmostVisibleWidget();if not w or w==r.ui then break end;UI:close(w)end
   assert(r.active)
   local count=0;r.showLightDialog=function()count=count+1;return true end
   local g=r:geometry()
   local function gesture(kind,x,y)
    UI:sendEvent(Event:new("Gesture",{ges=kind,pos=Geom:new{x=math.floor(x),y=math.floor(y)},time=time.now()}))
    UI:forceRePaint()
   end
   local ruler=g.h-g.footer+g.ruler_y
   local status=g.h-g.bottom_edge-1
   gesture("hold",g.w/2,ruler);assert(count==1 and r.footer_hold_consumed,"ruler hold not dispatched")
   gesture("hold_release",g.w/2,ruler);assert(not r.footer_hold_consumed)
   gesture("hold",g.w/2,status);assert(count==2,"status hold not dispatched")
   gesture("hold_release",g.w/2,status);assert(not r.footer_hold_consumed)
   r:setFooterAction("status_tap","light");gesture("tap",g.w/2,status);assert(count==3)
   r:setFooterAction("status_tap","none");local page=r.ui.rolling.current_page
   gesture("tap",g.w/2,status);assert(count==3 and page==r.ui.rolling.current_page,"disabled action leaked")
   r:setFooterAction("ruler_tap","progress");gesture("tap",g.w*.75,ruler)
   assert(r.ui.rolling.current_page~=page,"ruler jump failed")
   gesture("hold",g.w/2,math.floor(g.h/2));assert(count==3,"text hold dispatched light")
   f:write("PASS actual native touch zones: ruler/status hold, release, configurable tap, no-op, progress jump and text outside footer\n")
  end,debug.traceback)
  if not ok then f:write("FAIL ",err,"\n")end;f:close();UI:quit(ok and 0 or 1)
 end)
end
