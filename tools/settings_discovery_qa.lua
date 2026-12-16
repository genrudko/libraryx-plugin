return function(r,base,library_only)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry");local D=require("device")
 local lx=assert(library_only and r or r.ui.libraryx)
 local host=lx.ui
 local F=require("readerx_library_features")
 local f=assert(io.open(base.."/discovery.log","w"))
 local n=0
 local function pass(s)n=n+1;f:write("PASS "..s.."\n");f:flush()end
 local function top()return UI:getTopmostVisibleWidget()end
 local function paint()UI:forceRePaint()end
 local function tap(x,y,ges)
  UI:sendEvent(E:new("Gesture",{ges=ges or "tap",pos=G:new{x=math.floor(x),y=math.floor(y)},time=require("ui/time").now()}));paint()
 end
 local function shot(name) UI:setDirty("all","ui");paint();D.screen:shot(base.."/reports/"..name..".png") end
 local function closeTo(w)
  for _=1,16 do if top()==w then return end;assert(top(),"no parent");UI:close(top())end
  assert(top()==w,"cannot return to parent")
 end
 local function ctrl()return library_only and lx.readerx_library_settings or r.settings_controller end
 local function view()return assert(ctrl().view)end
 local function row(id)
  for _,x in ipairs(view().model.rows)do if x.id==id then return x end end
  error("missing row "..id)
 end
 local function go(id,ges)
  local v=view()
  local function hit() for _,h in ipairs(v.hits)do if h.id==id then return h end end end
  paint();local h=hit()
  if not h then
   v:frame().anchor=nil;v:frame().page=1;v:refresh();paint();h=hit()
   while not h and v:frame().page<#v.pages do v:turn(1);paint();h=hit()end
  end
  assert(h and ((ges=="hold" and h.hold) or (ges~="hold" and h.fn)),"unavailable "..id)
  tap(h.x+h.w/2,h.y+h.h/2,ges)
 end
 local function route(s)assert(view():frame().route==s,"expected "..s.." got "..view():frame().route)end
 local function bounds()
  local v=view()
  for _,p in ipairs(v.pages)do local y=0;for _,l in ipairs(p)do
   assert(l.y>=y and l.y+l.h<=v.h-v.header-v.footer,"row clipped")
   if l.lh then assert(l.lh+l.dh<=l.h,"text clipped")end;y=l.y+l.h
  end end
 end
 local function catalogTap(menu,id,ges)
  local index
  for i,it in ipairs(menu.item_table)do if it.readerx_feature==id then index=i;break end end
  assert(index,"missing catalog feature "..id)
  local p=math.ceil(index/menu.g.capacity);menu:onGotoPage(p);paint()
  local q=require("libraryxlayout").item(menu.g,index-menu.first+1)
  tap(q.x+q.w/2,q.y+q.h/2,ges)
 end
 UI:scheduleIn(1,function()
 local ok,err=xpcall(function()
  closeTo(host)
  lx:setLibraryRoot(assert(os.getenv("RX11_BOOKS")))
  G_reader_settings:flush()
  local cfg=F.load();cfg.home=false;cfg.opds_root=false;cfg.hidden={};cfg.saved={};F.save(cfg)
  local repo=require("libraryrepo").new()
  local scan=require("scanner").new(host,repo):scanRoot(lx:getLibraryRoot(),{force_reindex=true})
  assert(scan.indexed>=3);repo.storage:close()
  lx:openLibrary();paint()
  local menu=assert(lx.library_menu)
  assert(menu.item_table[2].readerx_feature=="shelves" and menu.item_table[3].readerx_feature=="network" and menu.item_table[4].readerx_feature=="settings")
  assert(not F.load().home);shot("library-main")
  pass("top-level LibraryX entries visible with pinning disabled")
  catalogTap(menu,"shelves","hold");assert(top()~=menu and top()~=host);closeTo(menu)
  catalogTap(menu,"shelves");local shelves=top();assert(shelves~=menu and #shelves.item_table>=8);shot("shelves")
  closeTo(menu);pass("real tap and hold on smart shelves")
  catalogTap(menu,"settings");route("library_settings")
  go("library_shelves");route("library_shelves");bounds();shot("shelf-settings")
  go("shelf_home","hold");assert(not F.load().home);assert(top()~=view());closeTo(view())
  go("shelf_home");assert(F.load().home);route("library_shelves")
  go("shelf:continue");route("library_shelf");go("shelf_visible");assert(F.load().hidden.continue)
  go("shelf_down");assert(F.load().order[2]=="continue");go("shelf_visible");assert(not F.load().hidden.continue)
  go("back");route("library_shelves");go("help");route("help_topic");assert(view():frame().args.topic=="shelves");bounds();shot("shelf-help")
  go("back");route("library_shelves");go("back");route("library_settings")
  pass("shelf settings save, pin/hide/reorder; hold does not change settings; contextual help returns")
  go("library_series");route("library_series");go("offer_next");assert(F.load().offer_next);go("back")
  go("library_network");route("library_network");bounds();shot("network-settings")
  assert(F.available(lx));go("opds_root");assert(F.load().opds_root)
  go("help");route("help_topic");assert(view():frame().args.topic=="network");bounds();shot("network-help");go("back")
  go("opds_add");local browser=assert(host.opds.opds_browser);assert(top()~=browser and top()~=host,"native add catalog dialog absent")
  closeTo(browser);browser.close_callback();paint();assert(top()==menu)
  pass("series settings and native OPDS add dialog from library settings")
  catalogTap(menu,"network");browser=assert(host.opds.opds_browser);assert(top()==browser);assert(G_reader_settings:readSetting("download_dir")==lx:getLibraryRoot());browser.close_callback();paint()
  pass("actual root OPDS entry opens native browser and selects download directory")
  catalogTap(menu,"settings");go("help");route("help_topic");bounds();go("help_contents");route("help_hub");bounds()
  local Help=require("readerxhelp")
  local lang=G_reader_settings:readSetting("language","ru")
  for _,language in ipairs({"ru","en"})do
   G_reader_settings:saveSetting("language",language)
   local ids=library_only and {"start","library","shelves","network","series"} or nil
   for _,topic in ipairs(Help.topics)do
    local available=not ids;for _,id in ipairs(ids or {})do if topic[1]==id then available=true end end
    if available then view():refresh();go("help_"..topic[1]);route("help_topic");bounds();go("back");route("help_hub")end
   end
  end
  G_reader_settings:saveSetting("language",lang);G_reader_settings:flush()
  ctrl():forceClose();assert(top()==menu)
  pass("all available help topics render within screen bounds in Russian and English")
  if not library_only then
   closeTo(host);assert(r:openSettings("root"));paint();bounds();shot("settings-main")
   go("maintenance");route("maintenance");bounds();shot("maintenance")
   go("compact_settings");route("compact_settings");assert(row("compact_interval"));go("help");route("help_topic");assert(view():frame().args.topic=="maintenance");go("back");go("back")
   go("updates");route("updates");go("back");go("diagnostics");route("diagnostics");go("back");go("full_backup");route("full_backup")
   ctrl():forceClose()
   pass("maintenance reorganized without losing update/backup/diagnostics routes")
  else pass("actual FileManager context works without an open document")end
 end,debug.traceback)
 if not ok then f:write("FAIL "..tostring(err).."\n");f:flush() else f:write("PASS TOTAL "..n.."\n")end
 f:close();UI:quit(ok and 0 or 1)
 end)
end
