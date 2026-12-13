return function(plugin,base)
 local UI=require("ui/uimanager");local Event=require("ui/event");local Geom=require("ui/geometry")
 local Device=require("device");local Screen=Device.screen;local time=require("ui/time")
 local z=plugin.zones;local r=plugin.ui;local f=assert(io.open(base.."/field-fixes.log","w"))
 local n=0
 local function pass(msg) n=n+1;f:write("PASS ",msg,"\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function top() return UI:getTopmostVisibleWidget() end
 local function closeModals()
  if r.menu.menu_container then r.menu:onTapCloseMenu() end
  for i=1,10 do local t=top();if not t or t==r then break end;UI:close(t) end
 end
 local function tap(x,y) UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=math.floor(x),y=math.floor(y)},time=time.now()})) end
 local function gesture(g,x,y) UI:sendEvent(Event:new("Gesture",{ges=g,pos=Geom:new{x=math.floor(x),y=math.floor(y)},time=time.now()})) end
 local function beforePage() return r.rolling.current_page end
 local function finish()
  assert(z:ensurePriority())
  z.enabled=false;z:ensurePriority()
  local original=r._ordered_touch_zones
  local serialized={}
  for _,id in ipairs(r.touch_zone_dg:serialize()) do if r._zones[id] then serialized[#serialized+1]=id end end
  assert(#original==#serialized)
  for i,id in ipairs(serialized) do assert(original[i].def.id==id) end
  pass("disabled grid restores exact native dispatch order")
  f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0)
 end
 later(.9,function()
  closeModals()
  assert(plugin.active)
  z.enabled=true
  z:_setSizes{left=20,right=30,top=22,bottom=28}
  z.profile.short={2,5,1,2,16,1,2,16,1}
  z:ensurePriority()
  -- Re-register a native forward zone across entire screen. Recreates
  -- losing priority dependencies on stock reconfiguration/rotation.
  local forward=r._zones.tap_forward.def
  r:registerTouchZones{{id="tap_forward",ges="tap",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},handler=forward.handler}}
  local pos={};for i,v in ipairs(r._ordered_touch_zones) do pos[v.def.id]=i end
  assert(pos.crossreader_tap_map<pos.tap_forward and pos.crossreader_tap_map<pos.readerconfigmenu_tap)
  pass("native re-registration retains grid priority")
  -- Emulate a leftover old CrossReader plugin registering its map late.
  local legacy=0
  r:registerTouchZones{{id="crossreader_tap_map",ges="tap",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},handler=function() legacy=legacy+1;return true end}}
  assert(r._zones.crossreader_tap_map.handler==z._handler)
  pass("late legacy map cannot replace ReaderX controller")
  local w,h=Screen:getWidth(),Screen:getHeight()
  local xs,ys=z.zones.boundaries(w,h,z.sizes)
  local x=(xs[2]+xs[3])/2
  local points={{x,ys[2]-2,5},{x,ys[2]+2,16},{x,ys[3]-2,16},{x,ys[3]+2,16},{x,h-plugin:geometry().footer-2,16}}
  local native_action=r.menu.onPressMenu
  local menu_count=0
  r.menu.onPressMenu=function(self,...) menu_count=menu_count+1;return true end
  local i=0
  local function checkPoint()
   i=i+1
   if i>#points then
    r.menu.onPressMenu=native_action
    assert(legacy==0)
    r:registerTouchZones{forward}
    z:_showZonePreview(true);local p=top()
    assert(p.name=="readerx_zone_preview" and p.map.w==w and p.map.h==h)
    local page=beforePage()
    tap(x,ys[3]+2);assert(p.last_zone==8 and p.last_hit==8 and beforePage()==page)
    UI:forceRePaint();Screen:shot(base.."/reports/beta8-tap-test.png")
    tap(x,ys[2]-2);assert(p.last_zone==2)
    tap(x,h-plugin:geometry().footer+plugin:geometry().ruler_y);assert(p.last_zone==nil)
    gesture("hold",x,ys[2]+10);assert(top()~=p)
    closeModals();pass("full-screen diagnostic coordinates and reserved ruler match")
    -- Real native rotation path from actual configurable quick-panel button.
    z:_setQuickMenu{version=3,rows={{"rotate_180"}}}
    local rotation=Screen:getRotationMode()
    local ptr=r.rolling.xpointer
    z:_quickPanel();local panel=top();local cell=panel.layout.cells[1]
    assert(cell.action=="rotate_180" and cell.enabled)
    tap(cell.x+cell.w/2,cell.y+cell.h/2)
    later(.5,function()
     assert(Screen:getRotationMode()==(rotation+2)%4)
     assert(r.rolling.xpointer==ptr)
     pass("quick panel invokes native 180 rotation without changing reading position")
     z:_dispatch("rotate_180")
     later(.5,function()
      assert(Screen:getRotationMode()==rotation)
      pass("second 180 rotation returns to original orientation")
      finish()
     end)
    end)
    return
   end
   local p=points[i];local page=beforePage();local old=menu_count
   tap(p[1],p[2])
   later(.2,function()
    assert(beforePage()==page,"page changed at point "..i)
    if p[3]==5 then assert(menu_count==old+1,"top main menu failed")
    else assert(top().name=="readerx_quick_panel","quick panel missing at point "..i);UI:close(top()) end
    pass("middle-column boundary sample "..i.." y="..math.floor(p[2]))
    checkPoint()
   end)
  end
  checkPoint()
 end)
end
