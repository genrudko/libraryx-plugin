return function(r,base)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry");local D=require("device")
 local host=r.ui;local menu=host.menu
 local case=os.getenv("RX25_CASE") or "default"
 local f=assert(io.open(base.."/menu25.log","w"));local n=0
 local function pass(s)n=n+1;f:write("PASS "..s.."\n");f:flush()end
 local function find()
  for i,t in ipairs(menu.tab_item_table)do if t.id=="tools"then return t,i end end
  error("tools tab absent")
 end
 local function ids(t)
  local s={};local count=0
  for i,x in ipairs(t)do
   if x.id=="readerx"then count=count+1 else s[#s+1]=x.id..(x.separator and "|" or "")end
  end
  return table.concat(s,","),count
 end
 UI:scheduleIn(1,function()
  local ok,err=xpcall(function()
   for _=1,8 do if UI:getTopmostVisibleWidget()==host then break end;UI:close(UI:getTopmostVisibleWidget())end
   assert(r.detach_menu_priority,"instance hook not installed")
   local M=require("readerxmenu")
   local original=M.prioritize
   local before,before_count,before_last
   M.prioritize=function(tabs)
    for _,tab in ipairs(tabs)do if tab.id=="tools"then before,before_count=ids(tab);before_last=tab[#tab] and tab[#tab].id;break end end
    return original(tabs)
   end
   menu:setUpdateItemTable()
   M.prioritize=original
   local tools,idx=find();local order,count=ids(tools)
   if case=="disabled" then
    assert(count==0);menu:setUpdateItemTable();local t=find();local _,c=ids(t);assert(c==0)
    pass("explicit disabled entry remains absent after rebuild");return
   elseif case=="explicit" then
    assert(count==1 and tools[2].id=="readerx" and not tools[2].new,"explicit custom position lost")
    menu:setUpdateItemTable();local t=find();assert(t[2].id=="readerx" and not t[2].new)
    pass("explicit custom position preserved after rebuild");return
   end
   assert(count==1 and tools[1].id=="readerx","not first")
   assert(before_count==1 and before_last=="readerx","native fallback not last")
   assert(before==order,"other items reordered")
   for _=1,3 do menu:setUpdateItemTable();local t=find();local s,c=ids(t);assert(t[1].id=="readerx" and c==1 and s==order)end
   pass("real MenuSorter fallback promoted; other items/separators identical; repeated rebuilds unique")
   assert(menu:onShowMenu(idx));UI:forceRePaint()
   local w=assert(menu.menu_container[1])
   assert(w.page==1 and w.item_table[1].id=="readerx")
   D.screen:shot(base.."/reports/tools-page1.png")
   local item
   for _,x in ipairs(w.item_group)do if x.item and x.item.id=="readerx"then item=x;break end end
   assert(item and item.dimen,"first menu item not visible")
   local g=item.dimen
   UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(g.x+g.w/2),y=math.floor(g.y+g.h/2)},time=require("ui/time").now()}));UI:forceRePaint()
   assert(r.settings_controller and r.settings_controller.view and r.settings_controller.view:frame().route=="root","settings not opened")
   assert(not menu.menu_container,"native menu left open")
   D.screen:shot(base.."/reports/readerx-settings.png")
   pass("tap first visible tools item opens ReaderX root and closes native menu")
   r.settings_controller:forceClose()
   assert(menu:onShowMenu(idx));UI:forceRePaint()
   assert(menu.menu_container[1].page==1 and menu.menu_container[1].item_table[1].id=="readerx")
   menu:onCloseReaderMenu()
   pass("reopen remains on first page")
  end,debug.traceback)
  if ok then f:write("PASS TOTAL "..n.."\n")else f:write("FAIL "..tostring(err).."\n")end
  f:close();UI:quit(ok and 0 or 1)
 end)
end
