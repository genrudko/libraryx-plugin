return function(plugin,base)
 local UI=require("ui/uimanager"); local Event=require("ui/event")
 local Geom=require("ui/geometry");local Screen=require("device").screen
 local time=require("ui/time")
 local z=plugin.zones;local r=plugin.ui;local f=assert(io.open(base.."/zone-sizes.log","w"))
 local n=0
 local function pass(...) n=n+1;for i=1,select("#",...) do f:write(tostring(select(i,...))," ") end;f:write("\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function tap(x,y) UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=math.floor(x),y=math.floor(y)},time=time.now()})) end
 local function top() return UI:getTopmostVisibleWidget() end
 local function button(dialog,needle)
  for _,row in ipairs(dialog.buttons or {}) do for _,b in ipairs(row) do if b.text and b.text:find(needle,1,true) then return b end end end
  error("missing "..needle)
 end
 local function shot(name) UI:forceRePaint();Screen:shot(base.."/reports/"..name..".png") end
 local function finish() z.enabled=false;z:_save();G_reader_settings:delSetting("page_turns_disable_tap");r:saveSettings();f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0) end
 local size={left=20,right=45,top=18,bottom=25}
 local index=0
 local function checkCells()
  index=index+1
  if index>9 then
   -- a point in the old center but in new right zone: verify it goes to right.
   for i=1,9 do z.profile.short[i]=0 end
   z.profile.short[6]=1
   local before=r.rolling.current_page
   tap(Screen:getWidth()*.59,Screen:getHeight()*.50)
   later(.3,function()
    assert(r.rolling.current_page==before+1)
    pass("PASS changed boundary differs from equal thirds")
    z.profile.short[5]=16
    local xs,ys=z.zones.boundaries(Screen:getWidth(),Screen:getHeight(),z.sizes)
    tap((xs[2]+xs[3])/2,(ys[2]+ys[3])/2)
    later(.25,function()
     assert(top().name=="readerx_quick_panel")
     UI:close(top())
     pass("PASS new middle zone opens quick panel")
     -- visual diagram and numeric controls
     z:_showEditor()
     button(top(),"Размеры зон и схема").callback()
     local d=top();shot("zone-size-menu")
     button(d,"Левый столбец").callback()
     local spin=top()
     assert(spin.value_min==5 and spin.value_max==45)
     spin.value=27
     spin.callback(spin);UI:close(spin)
     later(.15,function()
      assert(z.sizes.left==27 and z.sizes.right==45 and z.sizes.top==18 and z.sizes.bottom==25)
      pass("PASS real numeric dialog updates one edge without changing others")
      button(top(),"Показать схему").callback()
      local p=top();assert(p.name=="readerx_zone_preview")
      assert(math.abs(p.xs[2]/p.map.w-.27)<.001 and math.abs(p.ys[3]/p.map.h-.75)<.001)
      shot("zone-size-preview")
      pass("PASS actual-size schematic and reserved bars")
      local page=r.rolling.current_page
      if p.header_h>0 then tap(p.map.x+p.map.w/2,p.map.y+p.header_h/2);assert(top()==p) end
      assert(r.rolling.current_page==page)
      local x=(p.xs[2]+p.xs[3])/2;local y=(p.ys[2]+p.ys[3])/2
      tap(p.map.x+x,p.map.y+y)
      assert(top().buttons)
      -- choose the previous page action using the real callback and verify zone 5
      local pick=top()
      local matched
      for _,row in ipairs(pick.buttons) do
       for _,b in ipairs(row) do
        if b.text and (b.text=="Предыдущая страница" or b.text=="Previous page") then matched=b;break end
       end
       if matched then break end
      end
      assert(matched,"action picker missing previous-page action")
      matched.callback()
      assert(z.profile.short[5]==2 and r.rolling.current_page==page)
      pass("PASS tapping preview selects correct resized zone without paging")
      UI:close(top())
      z:_showZoneSizes()
      button(top(),"Равные трети").callback()
      assert(z.sizes.left==100/3 and z.sizes.bottom==100/3)
      pass("PASS reset restores exact original thirds")
      UI:close(top());z:_setSizes{left=27,right=45,top=18,bottom=25}
      local saved=G_reader_settings:readSetting("readerx_touch_zone_sizes")
      assert(saved.left==27 and saved.right==45 and saved.top==18 and saved.bottom==25)
      pass("PASS asymmetric sizes persisted, independent action profile retained")
      finish()
     end)
    end)
   end)
   return
  end
  local xs,ys=z.zones.boundaries(Screen:getWidth(),Screen:getHeight(),z.sizes)
  local row=math.floor((index-1)/3)+1;local col=(index-1)%3+1
  for i=1,9 do z.profile.short[i]=0 end
  z.profile.short[index]=1
  local before=r.rolling.current_page
  local w,h=Screen:getWidth(),Screen:getHeight()
  local x=(math.max(xs[col],w*.13)+math.min(xs[col+1],w*.87))/2
  local y=(math.max(ys[row],h*.13)+math.min(ys[row+1],h*.87))/2
  tap(x,y)
  later(.25,function()
   assert(top()==r and r.rolling.current_page==before+1,"zone "..index.." missed; before="..before.." after="..r.rolling.current_page.." top="..tostring(top().name))
   pass("PASS resized zone",index)
   checkCells()
  end)
 end
 later(.8,function()
  if top()~=r then UI:close(top()) end
  assert(z:ensurePriority())
  z.enabled=true;z:ensurePriority();z:_setSizes(size)
  G_reader_settings:saveSetting("page_turns_disable_tap",true)
  r:handleEvent(Event:new("GotoPage",10))
  later(.3,checkCells)
 end)
end
