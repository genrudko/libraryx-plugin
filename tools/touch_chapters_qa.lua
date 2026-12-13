return function(plugin,base)
 local UI=require("ui/uimanager")
 local Event=require("ui/event")
 local Geom=require("ui/geometry")
 local f=assert(io.open(base.."/touch-chapters.log","w"))
 local ui=plugin.ui
 local zones=plugin.zones
 local n=0
 local function out(...) for j=1,select("#",...) do f:write(tostring(select(j,...))," ") end;f:write("\n");f:flush() end
 local function pass(...) n=n+1;out("PASS",...) end
 local function guard(fn) return function() local ok,err=xpcall(fn,debug.traceback);if not ok then out("FAIL",err);f:close();UI:quit(1) end end end
 local function later(t,fn) UI:scheduleIn(t,guard(fn)) end
 local function touch(x,y)
  UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=x,y=y},time=require("ui/time").now()}))
 end
 local function tap(i)
  local g=plugin:geometry()
  touch(math.floor(((i-1)%3+.5)*g.w/3),math.floor((math.floor((i-1)/3)+.5)*g.h/3))
 end
 local function checkruler()
  local data=plugin:data();local g=plugin:geometry();local rw=g.w-2*g.margin
  local levels=ui.toc:getTocTicks()
  local marks=plugin:chapterMarkers(data.total,rw)
  local expected={}
  for depth,pages in pairs(levels) do
    for _,p in ipairs(pages) do
      if p>1 and p<data.total then
        local x=math.floor((rw-1)*p/data.total)
        if x>0 and x<rw-1 then expected[x]=math.min(expected[x] or depth,depth) end
      end
    end
  end
  local count=0;for _ in pairs(expected) do count=count+1 end
  assert(count>1 and #marks==count)
  for _,m in ipairs(marks) do assert(expected[m.x]==m.depth) end
  pass("actual TOC boundaries",count,"pages",data.total)
  -- Fixture uses differently sized chapters, ensure the raster intervals
  -- reflect that instead of a fixed decorative scale.
  local min,max
  for i=2,#marks do local gap=marks[i].x-marks[i-1].x;min=math.min(min or gap,gap);max=math.max(max or gap,gap) end
  assert(max>min+2,"fixture needs nonuniform chapters")
  pass("nonuniform intervals",min,max)
  local old=plugin.chapter_marker_cache
  ui:handleEvent(Event:new("SetFontSize",ui.font.configurable.font_size+2))
  later(.6,function()
   local new=plugin:data()
   local nextmarks=plugin:chapterMarkers(new.total,rw)
   assert(plugin.chapter_marker_cache~=old)
   assert(new.total~=data.total and #nextmarks>0)
   pass("chapter map rebuilt after pagination change",data.total,new.total)
   G_reader_settings:delSetting("page_turns_disable_tap")
   zones.enabled=false;zones:_save()
   ui:saveSettings()
   out("PASS TOTAL",n);f:close();UI:quit(0)
  end)
 end
 local function panelTests()
  local before=ui.rolling.current_page
  G_reader_settings:delSetting("page_turns_disable_tap")
  zones.profile.short[5]=0;tap(5)
  later(.25,function()
   assert(ui.rolling.current_page==before and UI:getTopmostVisibleWidget()==ui)
   pass("no-action cell consumes tap with native tap-to-turn on")
   G_reader_settings:saveSetting("page_turns_disable_tap",true)
   zones.profile.short[5]=16;tap(5)
   later(.3,function()
    local top=UI:getTopmostVisibleWidget()
    assert(top~=ui and top.name=="readerx_quick_panel","actual quick panel not opened")
    pass("middle-center quick panel with native tap-to-turn off")
    UI:close(top)
    later(.25,function()
     local g=plugin:geometry()
     touch(math.floor(g.w*.51),g.h-g.footer+g.ruler_y)
     later(.4,function()
      assert(ui.rolling.current_page>plugin:data().total*.45 and ui.rolling.current_page<plugin:data().total*.57)
      pass("ruler takes priority over grid")
      checkruler()
     end)
    end)
   end)
  end)
 end
 local i=0
 local function all()
  i=i+1
  if i>9 then panelTests();return end
  local before=ui.rolling.current_page
  tap(i)
  later(.25,function()
   assert(UI:getTopmostVisibleWidget()==ui,"unexpected modal in zone "..i)
   assert(ui.rolling.current_page==before+1,"zone "..i.." didn't turn page")
   pass("zone",i,"native tap-to-turn off",before,ui.rolling.current_page)
   all()
  end)
 end
 later(.8,function()
  local top=UI:getTopmostVisibleWidget()
  if top~=ui then UI:close(top) end
  assert(zones._priority_ok and zones:ensurePriority(),"gesture priority failed")
  zones.enabled=true;zones:ensurePriority();for j=1,9 do zones.profile.short[j]=1 end
  G_reader_settings:saveSetting("page_turns_disable_tap",true)
  ui:handleEvent(Event:new("GotoPage",10))
  later(.4,all)
 end)
end
