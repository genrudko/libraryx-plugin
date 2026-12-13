return function(plugin,base)
 local UI=require("ui/uimanager")
 local Event=require("ui/event")
 local Geom=require("ui/geometry")
 local Screen=require("device").screen
 local time=require("ui/time")
 local f=assert(io.open(base.."/quick-panel-qa.log","w"))
 local ui,zones=plugin.ui,plugin.zones
 local n=0
 local function pass(...) n=n+1;for j=1,select("#",...) do f:write(tostring(select(j,...))," ") end;f:write("\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function tap(x,y) UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=x,y=y},time=time.now()})) end
 local function panel() local p=UI:getTopmostVisibleWidget();assert(p.name=="readerx_quick_panel",tostring(p.name));return p end
 local function shot(name) UI:forceRePaint();Screen:shot(base.."/reports/"..name..".png") end
 local function finish() f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0) end
 later(.8,function()
  local top=UI:getTopmostVisibleWidget();if top~=ui then UI:close(top) end
  zones.enabled=true;zones:ensurePriority();zones.profile.short[2]=16;zones.profile.short[5]=16
  zones:_setQuickMenu(zones.quick_model.default())
  local w,h=Screen:getWidth(),Screen:getHeight()
  tap(math.floor(w/2),math.floor(h/6))
  later(.25,function()
   local p=panel()
   assert(#p.layout.cells==5 and p.layout.w==p.layout.cell*5 and p.layout.h==p.layout.cell)
   assert(math.abs(p.layout.x+p.layout.w/2-w/2)<=1)
   assert(p.layout.y<h/2)
   shot("quick-original-default")
   pass("PASS real tap opens anchored compact five-icon panel")
   local page=ui.rolling.current_page
   tap(5,h-5)
   later(.2,function()
    assert(UI:getTopmostVisibleWidget()==ui and page==ui.rolling.current_page)
    pass("PASS outside dismissal does not turn page")
    local cfg=zones.quick_model.default()
    for i,a in ipairs({"previous_page","next_page","table_of_contents","bookmarks","library","visual_styles","text_search","go_to_page","main_menu","recent_books"}) do cfg=assert(zones.quick_model.replace(cfg,i,a)) end
    zones:_setQuickMenu(cfg)
    tap(math.floor(w/2),math.floor(h/2))
    later(.25,function()
     local p=panel()
     assert(#p.layout.cells==10 and p.layout.h==2*p.layout.cell and p.layout.w==5*p.layout.cell)
     shot("quick-original-ten")
     pass("PASS configured two rows of five with icons")
     local c=p.layout.cells[2]
     local before=ui.rolling.current_page
     tap(c.x+c.w/2,c.y+c.h/2)
     later(.3,function()
      assert(UI:getTopmostVisibleWidget()==ui and ui.rolling.current_page==before+1)
      pass("PASS actual icon tap closes and turns page exactly once")
      zones:_quickPanel({x=1,y=h-1})
      later(.2,function()
       local p=panel()
       assert(p.layout.x>=0 and p.layout.y+p.layout.h<=h)
       pass("PASS edge anchored panel remains on screen")
       UI:close(p)
       zones:_setQuickMenu(zones.quick_model.default())
       zones:_quickPanel()
       later(.2,function()
        local p=panel();local c=p.layout.cells[3]
        tap(c.x+c.w/2,c.y+c.h/2)
        later(.3,function()
         local history=UI:getTopmostVisibleWidget()
         assert(history~=ui and history~=p)
         pass("PASS default recent-books action opens native history")
         UI:close(history)
         zones:_setQuickMenu({version=2,slots={}})
         zones:_quickPanel()
         later(.2,function()
          local p=panel();assert(#p.layout.cells==1 and p.layout.cells[1].action=="library")
          UI:close(p)
          pass("PASS empty configuration uses library fallback")
          zones:_setQuickMenu(cfg)
          assert(G_reader_settings:readSetting("readerx_quick_panel_v3").rows[2][5]=="recent_books")
          pass("PASS fixed ten-slot settings persisted")
          finish()
         end)
        end)
       end)
      end)
     end)
    end)
   end)
  end)
 end)
end
