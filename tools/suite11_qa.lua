return function(r,base)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry");local D=require("device")
 local f=assert(io.open(base.."/suite11.log","w"));local n,idx=0,0;local steps={};local v,owner,original,checkpoint
 local function pass(s)n=n+1;f:write("PASS "..s.."\n");f:flush() end
 local function step(s,fn,delay)steps[#steps+1]={s,fn,delay or .2}end
 local function repaint()UI:forceRePaint()end
 local function closeAll()
  if r.settings_controller then r.settings_controller:forceClose() end
  for i=1,15 do local w=UI:getTopmostVisibleWidget();if not w or w==r.ui then break end;UI:close(w)end
 end
 local function open(route)closeAll();assert(r:openSettings(route));v=assert(r.settings_controller.view);assert(v:frame().route==route);repaint()end
 local function go(id)
  local function find()for _,h in ipairs(v.hits)do if h.id==id then return h end end end
  local h=find()
  if not h then v:frame().anchor=nil;v:frame().page=1;v:refresh();repaint();h=find()
   while not h and v:frame().page<#v.pages do v:turn(1);repaint();h=find() end
  end
  assert(h and h.fn,"missing/disabled hit "..id.." on "..v:frame().route)
  UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(h.x+h.w/2),y=math.floor(h.y+h.h/2)},time=require("ui/time").now()}));repaint()
 end
 local function shot(name) UI:setDirty("all","ui");repaint();D.screen:shot(base.."/reports/"..name..".png") end
 local function confirm()local w=UI:getTopmostVisibleWidget();assert(w~=v and w.ok_callback);w.ok_callback();UI:close(w);repaint()end
 step("native settings composer enables layout",function()
  closeAll();assert(r.active and not r.bars)
  open("bars");go("custom_bars");assert(r.bars and r.bars.header)
  go("upper1");assert(v:frame().route=="bars_group");go("bar_add");assert(v:frame().route=="choice");go("choice:clock")
  assert(r.bars.upper[1][1]=="clock");closeAll();shot("custom-bars")
 end)
 step("immersive layout reserves zero margins; profile undo restores exact config",function()
  local M=require("readerxmodes");assert(M.apply(r,M.preset("immersive",r)));assert(r:geometry().footer==0 and r:geometry().header==0)
  shot("immersive")
  assert(M.undo(r));assert(r.bars and r.bars.upper[1][1]=="clock")
 end)
 step("named profile capture, JSON export/import and undo",function()
  local M=require("readerxmodes");local p=M.capture(r,{layout=true,typography=true,controls=true})
  assert(p.layout and p.typography and p.controls)
  assert(M.save(r,"QA Layout",p));assert(M.export(r));assert(M.remove(r,1));local ok,count=M.import(r);assert(ok and count==1)
  assert(M.apply(r,M.load(r)[1].profile));assert(M.undo(r))
  open("reading_modes");shot("profiles");closeAll()
 end)
 step("native Dispatcher profile slot executes a real registered action",function()
  local A=require("readerxactions");local p=assert(r.ui.profiles);p.data["QA native"]={settings={name="QA native"},set_night_mode=true}
  assert(A.setNative(1,"QA native"));assert(A.runNative(r,1))
  assert(G_reader_settings:isTrue("night_mode"),"native registered action did not run")
  p.data["QA native"].set_night_mode=false;assert(A.runNative(r,1));assert(not G_reader_settings:isTrue("night_mode"))
 end)
 step("native macro configuration and sequential execution",function()
  local A=require("readerxactions")
  assert(A.setMacro(1,{name="QA sequence",steps={"font_plus","hide_bars"}}))
  assert(A.runMacro(r,1))
 end)
 step("macro executed and terminated; quick-panel action exists",function()
  assert(not r.macro_running and r:geometry().header==0 and r:geometry().footer==0)
  assert(r.zones:_dispatch("reading_modes"));closeAll();r:setBars(nil)
 end,.8)
 step("actual indexed library shelves and series",function()
  local lx=assert(r.ui.libraryx)
  local root=assert(os.getenv("RX11_BOOKS"));G_reader_settings:saveSetting("libraryx_library_root",root)
  local Repo=require("libraryrepo");local repo=Repo.new();local Scanner=require("scanner")
  local scan=Scanner.new(r.ui,repo):scanRoot(root,{force_reindex=true})
  assert(scan.indexed>=3,"scan failed "..tostring(scan.indexed))
  local books=repo:listCatalogBooks();assert(#books>=3)
  local first
  for _,b in ipairs(books)do if b.path==r.ui.document.file then first=b end end
  assert(first,"current book absent")
  -- Native status is represented in the existing repository. Exercise real indexed data.
  local S=require("readerx_library_features");local ui=require("libraryui").new(lx,repo);lx.library_ui=ui
  local g=S.groupsFor(ui,first.path)[1];assert(g and #g.rows==3,"series metadata missing")
  g.rows[1].book.reading_status="complete"
  assert(S.nextBook(g,g.rows[1].book.path).path==g.rows[2].book.path)
  local c=S.load();c.home=true;c.saved={{name="QA all",filters={},unread=true}};S.save(c)
  assert(#S.shelfBooks(ui,"saved",books,c.saved[1])>=2)
  lx:openLibrary();repaint();assert(lx.library_menu);shot("smart-shelves")
  closeAll();assert(lx:openCurrentSeries());repaint();shot("series-progress");closeAll()
 end, .3)
 step("network catalog uses native OPDS UI and real loopback search/download",function()
  local lx=r.ui.libraryx;local S=require("readerx_library_features")
  local ui=lx.library_ui or require("libraryui").new(lx)
  local c=S.load();c.opds_root=true;S.save(c)
  assert(S.openNetwork(ui,"QA query"))
  assert(r.ui.opds.opds_browser)
  assert(G_reader_settings:readSetting("download_dir")==os.getenv("RX11_BOOKS"))
  local browser=r.ui.opds.opds_browser;local url=assert(os.getenv("RX11_OPDS"))
  browser:searchCatalog(url.."/search?q=%s")
  local dialog=UI:getTopmostVisibleWidget();assert(dialog:getInputText()=="QA query","query not passed to native dialog")
  dialog.buttons[1][2].callback();repaint()
  local found=false;for _,it in ipairs(browser.item_table)do if tostring(it.text):find("QA network book",1,true)then found=true end end
  assert(found,"OPDS feed entry missing")
  local path=os.getenv("RX11_BOOKS").."/downloaded.fb2"
  assert(browser:downloadFile(path,url.."/book.fb2",nil,nil,browser.file_downloaded_callback))
  assert(G_reader_settings:readSetting("readerx_library_download_pending")==true)
  local function read(p)local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
  assert(read(path)==read(base.."/network.fb2"))
  closeAll();lx:openLibrary();repaint()
  local pending=false;for _,it in ipairs(lx.library_menu.full_item_table or lx.library_menu.item_table)do if tostring(it.text):find("загруженные",1,true)then pending=true end end
  assert(pending,"download pending row absent");shot("opds-index");closeAll()

 end)
 step("sync center journal captures an exact pre-apply XPointer",function()
  owner=assert(r.ui["deluxe-sync"]);owner.store.data.settings.auto_sync=false;owner.store:flush()
  local J=require("readerxsyncjournal");assert(r.sync_journal);original=assert(J.location(owner));assert(original.kind=="xpointer")
  assert(r.sync_journal:key(true),"no local identity")
  r.ui:handleEvent(E:new("GotoPage",20))
 end)
 step("native remote application changes position and records history",function()
  local J=require("readerxsyncjournal");local target=assert(J.location(owner));assert(target.value~=original.value)
  r.ui:handleEvent(E:new("GotoXPointer",original.value))
  owner:applyRemotePosition({progress=target.value,percentage=.1,servers={{document=owner:getDocumentDigest()}}})
 end,.4)
 step("checkpoint and restore return original position",function()
  local J=require("readerxsyncjournal");local list=r.sync_journal:checkpoints();assert(#list>=1)
  checkpoint=list[1];assert(checkpoint.location.value==original.value)
  local restored;assert(r.sync_journal:restore(checkpoint.id,function(ok)restored=ok;assert(ok,"restore mismatch")end))
  open("sync_status");shot("sync-center");closeAll()
 end,.4)
 step("restored position and persisted journal",function()
  local J=require("readerxsyncjournal");assert(J.location(owner).value==original.value)
  assert(#r.sync_journal:history()>=2)
 end)
 step("compact backup, verified manifest, no index/code and redacted report",function()
  local M=require("readerxmaintenance");local B=require("readerxbackup");local ok,path,count=M.create(r)
  assert(ok,path);assert(count>0);local m=B.inspect(path);assert(m.compact==true)
  for _,x in ipairs(m.files)do assert(not x.name:find("plugins/",1,true) and not x.name:find(".sqlite",1,true)) end
  local file=M.export(r);local h=assert(io.open(file));local raw=h:read("*a");h:close();assert(not raw:find(os.getenv("RX11_BOOKS"),1,true))
  local report=require("json").decode(raw);assert(report.readerx==require("readerxupdater").VERSION and report.libraryx~="unknown")
  open("maintenance");shot("maintenance");closeAll()
 end)
 local function nextStep()
  idx=idx+1;local s=steps[idx]
  if not s then f:write("PASS TOTAL "..n.."\n");f:close();UI:quit(0);return end
  local ok,err=xpcall(s[2],debug.traceback)
  if not ok then f:write("FAIL "..s[1].."\n"..tostring(err).."\n");f:close();UI:quit(1);return end
  pass(s[1]);UI:scheduleIn(s[3],nextStep)
 end
 UI:scheduleIn(.8,nextStep)
end
