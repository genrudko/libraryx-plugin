return function(plugin,base)
 local UI=require("ui/uimanager"); local Screen=require("device").screen
 local Event=require("ui/event"); local Geom=require("ui/geometry");local time=require("ui/time")
 local z=plugin.zones;local r=plugin.ui;local f=assert(io.open(base.."/quick-custom.log","w"))
 local n=0
 local function pass(msg) n=n+1;f:write("PASS ",msg,"\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function tap(x,y) UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=math.floor(x),y=math.floor(y)},time=time.now()})) end
 local function top() return UI:getTopmostVisibleWidget() end
 local function cell(p,row,col)
  for _,c in ipairs(p.layout.cells) do if c.row==row and c.col==col then return c end end
  error("missing cell "..row.."."..col)
 end
 local function press(p,row,col)
  local c=cell(p,row,col);assert(c.enabled);tap(c.x+c.w/2,c.y+c.h/2)
 end
 local function shot(name) UI:forceRePaint();Screen:shot(base.."/reports/"..name..".png") end
 local function finish() f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0) end
 local function findButton(dialog,needle)
  for _,row in ipairs(dialog.buttons or {}) do
   for _,b in ipairs(row) do if b.text and b.text:find(needle,1,true) then return b end end
  end
  error("missing button "..needle)
 end
 later(.8,function()
  if top()~=r then UI:close(top()) end
  local cfg={version=3,rows={{"previous_chapter","next_chapter","recent_books","rotate_left","rotate_right","table_of_contents"},
   {"font_smaller","font_bigger","none"},{"bookmarks","text_search","edit_panel","dictionary"}},size=74,icon=54,align="left",anchor="center",keep_empty=true}
  z:_setQuickMenu(cfg)
  z:_quickPanel()
  later(.25,function()
   local p=top();local g=p.layout;assert(#g.cells==13 and g.w==6*g.cell and g.h==3*g.cell)
   assert(math.abs(g.y+g.h/2-Screen:getHeight()/2)<=1)
   assert(cell(p,2,1).x==g.x and cell(p,3,1).x==g.x)
   shot("quick-custom-6-3-4")
   pass("real variable 6/3/4 rows; center anchor; size and icon scale")
   local blank=cell(p,2,3);tap(blank.x+blank.w/2,blank.y+blank.h/2)
   assert(top()==p and not blank.enabled)
   pass("retained empty position does not act or close")
   UI:close(p);z:_quickPanel(nil,true)
   later(.2,function()
    local p=top();assert(p.editing);shot("quick-custom-editor")
    press(p,2,3)
    local picker=top();assert(picker.buttons)
    findButton(picker,"Библиотека").callback()
    assert(z.quick_menu.rows[2][3]=="library" and top().editing)
    pass("visual editor assigns empty position via real tap")
    p=top();press(p,2,3);picker=top()
    picker.buttons[1][1].callback()
    assert(z.quick_menu.rows[2][2]=="library" and z.quick_menu.rows[2][3]=="font_bigger")
    pass("reorder across slots preserves both commands")
    UI:close(top());z:_showQuickMenuEditor()
    local editor=top()
    findButton(editor,"Ряд 3:").callback()
    local row=top();findButton(row,"Добавить позицию").callback()
    assert(#z.quick_menu.rows[3]==5)
    pass("row editor adds position")
    UI:close(top());z:_showQuickMenuEditor()
    findButton(top(),"Добавить ряд").callback()
    assert(#z.quick_menu.rows==4 and #z.quick_menu.rows[4]==1)
    pass("editor adds independent row")
    UI:close(top())
    z:_setQuickMenu(z.quick_model.set(z.quick_menu,"anchor","bottom"))
    z:_setQuickMenu(z.quick_model.set(z.quick_menu,"align","right"))
    z:_quickPanel()
    later(.2,function()
     local p=top();local g=p.layout
     assert(g.y+g.h<=Screen:getHeight() and g.y>0)
     assert(cell(p,2,3).x+g.cell==g.x+g.w)
     pass("right-aligned rows and bottom placement")
     local before=r.font.configurable.font_size
     press(p,2,3)
     later(.5,function()
      assert(r.font.configurable.font_size>before)
      pass("font increase icon performs real native action")
      z:_quickPanel()
      later(.2,function()
       press(top(),2,1)
       later(.5,function()
        assert(r.font.configurable.font_size==before)
        pass("font decrease icon restores previous value")
        z:_quickPanel()
        later(.2,function()
         press(top(),3,3)
         assert(top().name=="readerx_settings" and top():frame().route=="quick")
         pass("optional settings icon opens unified panel editor")
         top():requestClose()
         local saved=G_reader_settings:readSetting("readerx_quick_panel_v3")
         assert(saved.version==3 and #saved.rows==4 and saved.anchor=="bottom" and saved.align=="right")
         pass("custom shape/options persisted")
         finish()
        end)
       end)
      end)
     end)
    end)
   end)
  end)
 end)
end
