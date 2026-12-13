return function(r,base)
 local UI=require("ui/uimanager");local Event=require("ui/event");local Geom=require("ui/geometry")
 local Device=require("device");local Screen=Device.screen;local time=require("ui/time")
 local z,s=r.zones,r.styles
 local f=assert(io.open(base.."/settings-center.log","w"))
 local n=0;local v;local steps={};local index=0
 local lang=G_reader_settings:readSetting("language","en")
 local function pass(msg) n=n+1;f:write("PASS ",msg,"\n");f:flush() end
 local function step(msg,fn,delay) steps[#steps+1]={msg,fn,delay or .1} end
 local function top() return UI:getTopmostVisibleWidget() end
 local function assertRoute(route)
  assert(UI:isWidgetShown(v) and not v.closed,"settings dismissed")
  assert(v:frame().route==route,"expected "..route.." got "..v:frame().route)
 end
 local function repaint() UI:forceRePaint() end
 local function shot(name) UI:setDirty("all","ui");repaint();Screen:shot(base.."/reports/beta10-"..name..".png") end
 local function tap(x,y,ges)
  UI:sendEvent(Event:new("Gesture",{ges=ges or "tap",pos=Geom:new{x=math.floor(x),y=math.floor(y)},time=time.now()}))
  repaint()
 end
 local function hit(id)
  repaint()
  local function find() for _,h in ipairs(v.hits) do if h.id==id then return h end end end
  local h=find()
  if not h then
   v:frame().anchor=nil;v:frame().page=1;v:refresh();repaint();h=find()
   while not h and v:frame().page<#v.pages do v:turn(1);repaint();h=find() end
  end
  assert(h,"missing hit "..id.." on "..v:frame().route)
  assert(h.fn,"disabled hit "..id)
  return h
 end
 local function go(id)
  local h=hit(id);tap(h.x+h.w/2,h.y+h.h/2)
 end
 local function toRoot()
  while #v.stack>1 do go("back") end
  assertRoute("root")
 end
 local function closeChild()
  for i=1,10 do local w=top();if w==v then return end
   assert(w and w~=r.ui,"settings not beneath dialog")
   UI:close(w)
  end
 end
 local function assertBounds()
  for _,page in ipairs(v.pages) do
   local y=0
   for _,l in ipairs(page) do
    assert(l.y>=y,"overlapping row")
    assert(l.y+l.h<=v.h-v.header-v.footer,"row clipped")
    if l.lh then assert(l.lh+l.dh<=l.h,"text clipped") end
    if l.grid then
     for _,c in ipairs(l.cells) do assert(c.x>=0 and c.y>=0 and c.x+c.w<=l.grid.w+1 and c.y+c.h<=l.grid.h+1,"preview cell clipped") end
    end
    y=l.y+l.h
   end
  end
  for _,h in ipairs(v.hits) do assert(h.x>=0 and h.y>=0 and h.x+h.w<=v.w and h.y+h.h<=v.h,"hit outside screen") end
 end
 local function spin(value,apply,outside)
  local d=top();assert(d~=v and d.value_widget,"numeric dialog missing")
  assert(UI:isWidgetShown(v),"numeric parent absent")
  d.value_widget.value=value;d.value_widget:update()
  repaint()
  if outside then tap(1,1)
  else
   local last=d.layout[#d.layout]
   local b=last[apply and #last or #last-1];assert(b and b.callback,"numeric button missing")
   b.callback();repaint()
  end
  assert(not UI:isWidgetShown(d),"numeric dialog failed to close")
  assert(UI:isWidgetShown(v),"numeric parent lost")
 end
 local function confirm(ok)
  local d=top()
  assert(d~=v and type(d.ok_callback)=="function","confirmation missing")
  if ok then d.ok_callback() else d.cancel_callback() end
  UI:close(d);repaint()
 end
 local function itemRow(id)
  for _,rr in ipairs(v.model.rows) do if rr.id==id then return rr end end
 end
 local function nativeEntry()
  r.ui.menu:onShowMenu()
  local tm=r.ui.menu.menu_container[1]
  local found
  for k,items in ipairs(tm.tab_item_table) do
   for _,i in ipairs(items) do
    local text=i.text_func and i.text_func() or i.text
    if text and text:find("ReaderX",1,true) and not i.sub_item_table then
     tm:switchMenuTab(k);tm:onMenuSelect(i);found=true;break
    end
   end
   if found then break end
  end
  assert(found,"native ReaderX entry not found")
  v=assert(r.settings_controller.view)
  repaint()
 end
 local p
 step("native entry opens one full-screen settings surface",function()
  for i=1,8 do local w=top();if w==r.ui then break end;UI:close(w) end
  p=assert(r.ui["deluxe-sync"],"Deluxe-Sync not loaded")
  p.store.data.servers={{id="rx-test",name="Loopback QA",url="http://127.0.0.1:18879",username="test-only",userkey="test-only",
   enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}}
  p.store.data.settings.auto_sync=false;p.store:flush()
  -- Exercise Kindle-only options on SDL; do not start a radio session.
  local Network=require("ui/network/manager")
  Device.hasWifiToggle=function() return true end
  Device.isKindle=function() return true end
  Device.hasWifiRestore=function() return true end
  Network.restoreWifiAsync=function() error("unexpected radio wake in settings QA") end
  nativeEntry();assertRoute("root");assert(#v.stack==1 and not r.ui.menu.menu_container)
  assertBounds();shot("root")
 end)
 step("sync setting apply, cancel and outside return to exact parent",function()
  go("sync");assertRoute("sync");shot("sync")
  go("interval");spin(5,true);assertRoute("sync");assert(r.sync_interval==5)
  go("interval");spin(12,false);assertRoute("sync");assert(r.sync_interval==5)
  go("interval");spin(17,false,true);assertRoute("sync");assert(r.sync_interval==5)
  assert(itemRow("interval").value:find("5",1,true));assertBounds()
 end)
 step("Wi-Fi policy and native auto-sync save without leaving section",function()
  go("wifi_mode");assertRoute("choice");go("choice:temporary");assertRoute("sync");assert(r.sync_wifi_mode=="temporary")
  go("auto");assert(p.store.data.settings.auto_sync==true);go("auto");assert(p.store.data.settings.auto_sync==false)
  assert(G_reader_settings:readSetting("readerx_sync_wifi_mode")=="temporary")
 end)
 step("Deluxe-Sync conflict strategy and external server return",function()
  go("deluxe");assertRoute("deluxe");go("sync_forward");go("choice:prompt")
  assertRoute("deluxe");assert(p.store.data.settings.sync_forward=="prompt")
  go("sync_backward");go("choice:never");assertRoute("deluxe");assert(p.store.data.settings.sync_backward=="never")
  go("servers");assert(top()~=v and UI:isWidgetShown(v));top():onClose();repaint()
  assertRoute("deluxe");go("back");assertRoute("sync");go("sync_status");assertRoute("sync_status");assertBounds();go("back");toRoot()
 end)
 step("layout scale and switches remain in place",function()
  go("layout");local old=r.show_wifi;go("wifi_indicator");assert(r.show_wifi~=old);go("wifi_indicator");assert(r.show_wifi==old)
  go("scale");go("choice:130");assert(r.scale==130);assertRoute("layout")
  go("scale");go("choice:100");assert(r.scale==100)
  go("spacing");assertRoute("spacing");go("top_edge");spin(7,true);assert(r.spacing.top_edge==7)
  go("bottom_edge");spin(11,true);assert(r.spacing.bottom_edge==11)
  go("top_gap");spin(2,true);assert(r.spacing.top_gap==2)
  go("bottom_gap");spin(4,true);assert(r.spacing.bottom_gap==4)
  assertRoute("spacing");shot("spacing");go("spacing_reset");confirm(false);assert(r.spacing.top_edge==7)
 end,.3)
 step("page preview returns to same settings without turning page",function()
  local page=r.ui.rolling.current_page
  go("spacing_preview");assert(v.preview and not v.covers_fullscreen)
  shot("page-preview");go("preview_back");assert(not v.preview and v.covers_fullscreen)
  assertRoute("spacing");assert(r.ui.rolling.current_page==page);go("back");toRoot()
 end,.3)
 step("native font and four text margins use same surface",function()
  go("text");assertRoute("text");shot("text")
  local cfg=r.ui.font.configurable
  go("font_size");spin(cfg.font_size+1,true);assertRoute("text");closeChild()
  go("line_spacing");spin(105,true);assert(cfg.line_spacing==105);closeChild()
  go("margins");assertRoute("margins");for i=1,4 do go("margin_"..i);spin(10+i,true);closeChild() end
  for i=1,4 do assert(r.ui.typeset.unscaled_margins[i]==10+i) end
  assertRoute("margins");go("back")
 end,.4)
 step("all semantic style controls and scoped draft application",function()
  go("heading");assertRoute("style");go("size");spin(155,true);assert(s.draft.heading.size==155 and s.preview_active)
  go("bold");assert(s.draft.heading.bold==false);go("bold");assert(s.draft.heading.bold==true)
  go("align");go("choice:left");assert(s.draft.heading.align=="left")
  go("page_start");go("choice:always");assert(s.draft.heading.page_start=="always")
  go("font");assertRoute("fonts");go("font:1");assertRoute("style");assert(s.draft.heading.font=="")
  shot("style");go("style_apply");assertRoute("style_apply")
  go("style_preview");assert(v.preview);go("preview_back");assertRoute("style_apply")
  go("style_book");assert(not s.preview_active and r.ui.doc_settings:readSetting("crossreader_book_style").heading.size==155)
  assertRoute("style_apply");go("back");go("back");assertRoute("text")
  for _,sec in ipairs{"subtitle","epigraph","author","paragraph"} do
   go(sec);assertRoute("style");assertBounds()
   for _,field in ipairs(s:settingsFields(sec)) do assert(itemRow(field.key),"missing semantic control "..sec.."."..field.key) end
   if sec=="subtitle" then go("size");spin(120,true);assert(s.draft.subtitle.size==120)
   elseif sec=="epigraph" then go("left");spin(17,true);go("right");spin(8,true);assert(s.draft.epigraph.left==17 and s.draft.epigraph.right==8)
   elseif sec=="author" then go("align");go("choice:center");assert(s.draft.author.align=="center")
   else go("indent");spin(1.7,true);go("gap");spin(.5,true);assert(s.draft.paragraph.indent==1.7 and s.draft.paragraph.gap==.5) end
   go("back")
  end
  go("style_apply");go("style_revert");assert(not s.preview_active);go("back")
 end,.4)
 step("unsaved style exit is explicit and cancellation preserves exact editor",function()
  go("heading");go("italic");assert(s.preview_active)
  go("close");assertRoute("close_draft");go("close_cancel");assertRoute("style")
  go("close");go("close_discard");assert(not UI:isWidgetShown(v) and not s.preview_active)
  assert(r.ui.doc_settings:readSetting("crossreader_book_style").heading.size==155)
  r:openSettings();v=r.settings_controller.view;repaint();assertRoute("root")
 end)
 step("zone diagram assignment returns directly to originating diagram",function()
  go("zones");assertRoute("zones");go("grid_enabled");assert(z.enabled)
  shot("zones");go("zone:8");assertRoute("zone_action")
  local found
  for _,g in ipairs(r.settings_controller:zoneCategories(z)) do
   for _,a in ipairs(g.actions) do if a==16 then found=g.key end end
  end
  assert(found);go(found);go("action:16")
  assertRoute("zones");assert(z.profile.short[8]==16 and z.enabled)
  go("zone_assignments");assertRoute("zone_assignments");go("zone:2");go("none");assertRoute("zone_assignments");assert(z.profile.short[2]==0);go("back")
 end)
 step("asymmetric zone dimensions apply and outside cancel remain in same page",function()
  go("zone_sizes");assertRoute("zone_sizes");go("left");spin(23,true);assert(z.sizes.left==23)
  go("top");spin(26,true);assert(z.sizes.top==26)
  go("bottom");spin(29,true);assert(z.sizes.bottom==29)
  go("right");spin(28,true);assert(z.sizes.right==28)
  go("left");spin(35,false,true);assert(z.sizes.left==23)
  shot("zone_sizes");assertBounds();go("back");go("zone_test")
  local preview=top();assert(preview.name=="readerx_zone_preview")
  local before=r.ui.rolling.current_page
  tap(Screen:getWidth()*.5,Screen:getHeight()*.7);assert(preview.last_hit and r.ui.rolling.current_page==before)
  tap(Screen:getWidth()*.5,Screen:getHeight()*.7,"hold");assertRoute("zones");assert(top()==v);toRoot()
 end)
 step("quick editor categories cover every supported action exactly once",function()
  local seen={}
  for _,g in ipairs(r.settings_controller:quickCategories(z)) do
   for _,a in ipairs(g.actions) do assert(not seen[a],"duplicate action "..a);seen[a]=true end
  end
  for _,a in ipairs(z.quick_model.actions) do assert(seen[a],"missing action "..a) end
  local ids={}
  for _,g in ipairs(r.settings_controller:zoneCategories(z)) do
   for _,a in ipairs(g.actions) do assert(not ids[a]);ids[a]=true end
  end
  for _,a in ipairs(z:settingsActions()) do assert(a.id==0 or ids[a.id]) end
  go("quick");assertRoute("quick");shot("quick");go("quick:1:1");assertRoute("quick_cell")
  go("choose_action");go("screen");go("action:rotate_180");assertRoute("quick_cell");assert(z.quick_menu.rows[1][1]=="rotate_180")
  go("back");assertRoute("quick")
 end)
 step("row editing returns to row and preserves page; move across rows",function()
  go("quick_rows");go("row:1");assertRoute("quick_row")
  go("cell:2");go("choose_action");go("sync");go("action:deluxe_push")
  assertRoute("quick_cell");assert(z.quick_menu.rows[1][2]=="deluxe_push");go("back");assertRoute("quick_row")
  go("add_cell");assert(#z.quick_menu.rows[1]==6);go("cell:6");go("move_next")
  assert(v:frame().args.row==2 and v:frame().args.col==1)
  go("back");assertRoute("quick_row");assert(v:frame().args.row==2)
  go("cell:1");go("delete_cell");confirm(true);assertRoute("quick_row");assert(#z.quick_menu.rows[2]==4)
  go("back");assertRoute("quick_rows");go("add_row");assertRoute("quick_row");assert(#z.quick_menu.rows==3)
  go("remove_row");confirm(true);assertRoute("quick_rows");assert(#z.quick_menu.rows==2);go("back");assertRoute("quick")
 end)
 step("quick appearance, actual panel preview and preserved layout",function()
  go("quick_appearance");go("size");spin(80,true);go("icon");spin(60,true)
  go("align");go("choice:left");go("anchor");go("choice:bottom");go("keep_empty")
  assert(z.quick_menu.size==80 and z.quick_menu.icon==60 and z.quick_menu.align=="left" and z.quick_menu.anchor=="bottom" and z.quick_menu.keep_empty)
  shot("quick_appearance");go("quick_preview");local panel=top();assert(panel.name=="readerx_quick_panel" and v.preview)
  local pg=r.ui.rolling.current_page
  panel:onClose();repaint();assertRoute("quick_appearance");assert(not v.preview and r.ui.rolling.current_page==pg)
  go("back");go("quick_reset");confirm(false);assert(z.quick_menu.size==80);toRoot()
 end)
 step("named profiles saved through native input, list returns to same screen",function()
  go("profiles");assertRoute("profiles");shot("profiles")
  go("compact");assert(s.preview_active)
  go("named_save");local d=top();assert(d~=v and d.setInputText)
  d:setInputText("ReaderX QA "..lang);d.buttons[1][2].callback();repaint();closeChild()
  assert(s.named_library.find(s.named_profiles,"ReaderX QA "..lang));assertRoute("profiles")
  go("named");assertRoute("named");go("named:1");assertRoute("named_profile")
  go("preview_named");assertRoute("style_apply")
  go("style_global");confirm(true);assert(not s.preview_active and s.global_profile)
  go("back");assertRoute("named_profile");go("overwrite_named");confirm(false);assertRoute("named_profile")
  go("overwrite_named");confirm(true);closeChild();assertRoute("named_profile")
  go("delete_named");confirm(false);assert(s.named_library.find(s.named_profiles,"ReaderX QA "..lang))
  go("back");go("back")
 end,.3)
 step("archive creation and review preserve navigation; destructive reset cancel",function()
  go("export");closeChild();assertRoute("profiles")
  go("archives");assertRoute("archives");go("archive:1");assertRoute("archive");assert(itemRow("import_named") and itemRow("import_zones"))
  go("import_style");closeChild();assertRoute("style_apply");assert(s.preview_active);go("style_revert");go("back");assertRoute("archive")
  local expected=z.profile.short[8];z.profile.short[8]=1;z:_save()
  go("import_zones");confirm(true);closeChild();assertRoute("archive");assert(z.profile.short[8]==expected)
  go("import_named");closeChild();assertRoute("archive")
  go("back");go("back");go("reset_all");confirm(false);assert(s.global_profile)
  assertRoute("profiles");toRoot()
 end)
 step("page navigation retains selected list location after returning",function()
  go("zones");go("zone_assignments")
  local parent=v:frame()
  local p=hit("zone:9");local selected=parent.page
  tap(p.x+p.w/2,p.y+p.h/2);assertRoute("zone_action");go("none")
  assert(v:frame()==parent and v:frame().page==selected,"parent page lost")
  go("back");toRoot()
  go("quick");go("quick:1:1");go("choose_action");go("nav")
  assertRoute("action_group")
  if #v.pages>1 then go("next");assert(v:frame().page==2);go("prev");assert(v:frame().page==1) end
  assertBounds();go("back");go("back");go("back");toRoot()
 end)
 step("exit and direct shortcut preserve settings, no stray modal",function()
  go("close");assert(not UI:isWidgetShown(v))
  assert(z:_dispatch("readerx_settings"));v=r.settings_controller.view;repaint();assertRoute("root")
  go("close");assert(z:_dispatch("edit_panel"));v=r.settings_controller.view;repaint();assertRoute("quick")
  go("back");assertRoute("root");go("close");assert(r.settings_controller.view==nil)
  assert(G_reader_settings:readSetting("readerx_sync_interval")==5)
  assert(G_reader_settings:readSetting("readerx_touch_zone_sizes").left==23)
  assert(G_reader_settings:readSetting("readerx_quick_panel_v3").size==80)
  assert(G_reader_settings:readSetting("readerx_quick_panel_v3").rows[1][1]=="rotate_180")
  assert(s.global_profile and s.named_library.find(s.named_profiles,"ReaderX QA "..lang))
  p.store.data.settings.auto_sync=false;p.store.data.servers={};p.store:flush()
  r.ui:saveSettings()
 end)
 local function run()
  index=index+1;local st=steps[index]
  if not st then f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0);return end
  local ok,err=xpcall(st[2],debug.traceback)
  if not ok then f:write("FAIL ",st[1],"\n",err,"\n");f:close();UI:quit(1);return end
  pass(st[1]);UI:scheduleIn(st[3],run)
 end
 UI:scheduleIn(1,run)
end
