return function(r,base)
 local UI=require("ui/uimanager");local Event=require("ui/event");local Geom=require("ui/geometry")
 local Device=require("device");local Screen=Device.screen;local time=require("ui/time")
 local f=assert(io.open(base.."/settings-formats.log","w"))
 local n=0
 local function pass(msg) n=n+1;f:write("PASS ",msg,"\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function top() return UI:getTopmostVisibleWidget() end
 local function finish() f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0) end
 later(1,function()
  for i=1,5 do if top()==r.ui then break end;UI:close(top()) end
  r:openSettings();local v=r.settings_controller.view;UI:forceRePaint()
  local function go(id)
   UI:forceRePaint()
   local function find() for _,h in ipairs(v.hits) do if h.id==id then return h end end end
   local h=find()
   if not h then v:frame().anchor=nil;v:frame().page=1;v:refresh();UI:forceRePaint();h=find()
    while not h and v:frame().page<#v.pages do v:turn(1);UI:forceRePaint();h=find() end
   end
   assert(h and h.fn,"missing "..id.." on "..v:frame().route)
   UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=math.floor(h.x+h.w/2),y=math.floor(h.y+h.h/2)},time=time.now()}));UI:forceRePaint()
  end
  local function row(id) for _,a in ipairs(v.model.rows) do if a.id==id then return a end end end
  go("sync")
  assert(row("no_client") and row("push").enabled==false and row("pull").enabled==false and row("deluxe").enabled==false)
  go("back")
  pass("no Deluxe-Sync: visible disabled actions, no crash")
  go("text")
  local s=r.styles
  local fmt=s and s.format
  if fmt=="epub" then
   assert(r.settings_controller:styleReady())
   go("epigraph");assert(row("epub_mode"))
   go("epub_mode");go("choice:common")
   assert(v:frame().route=="style" and s.styles.epubMode(s.draft)=="common" and s.preview_active)
   go("epub_mode");go("choice:exact")
   assert(s.styles.epubMode(s.draft)=="exact")
   go("style_apply");go("style_revert");assert(not s.preview_active)
   pass("EPUB-specific epigraph markup editor applies and reverts")
   go("back");go("back");go("back")
  else
   assert(not r.settings_controller:styleReady() and row("unsupported"))
   pass("non-FB2/EPUB: native typography retained, semantic styles disabled")
   go("back")
  end
  assert(v:frame().route=="root")
  go("zones");assert(v:frame().route=="zones")
  local frame=v:frame()
  local before=Screen:getRotationMode()
  r.ui:handleEvent(Event:new("IterateRotation",false))
  later(.6,function()
   assert(Screen:getRotationMode()==(before+1)%4)
   assert(UI:isWidgetShown(v) and v:frame()==frame and v.w==Screen:getWidth() and v.h==Screen:getHeight())
   UI:forceRePaint()
   for _,hit in ipairs(v.hits) do assert(hit.x+hit.w<=v.w and hit.y+hit.h<=v.h) end
   pass("actual rotation while settings open preserves current route and recomputes geometry")
   go("back");go("close");assert(r.settings_controller.view==nil)
   finish()
  end)
 end)
end
