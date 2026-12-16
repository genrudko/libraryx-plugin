return function(r,base)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry")
 local R=require("libraryxremote");local RU=require("libraryxremoteui")
 local Repo=require("libraryrepo");local lfs=require("libs/libkoreader-lfs")
 local Doc=require("docsettings");local Reader=require("apps/reader/readerui")
 local shared=package.loaded.readerx_remote_qa_state
 if not shared then shared={phase="start",n=0};package.loaded.readerx_remote_qa_state=shared end
 local f=assert(io.open(base.."/remote-ui.log","a"))
 local function pass(s)shared.n=shared.n+1;f:write("PASS "..s.."\n");f:flush()end
 local function stop(err)f:write(err and "FAIL "..tostring(err).."\n" or "PASS TOTAL "..shared.n.."\n");f:close();UI:quit(err and 1 or 0)end
 local function safe(fn)return function(...)local a={...};local ok,e=xpcall(function()fn(unpack(a))end,debug.traceback);if not ok then stop(e)end end end
 local function await(fn,done,n)
  n=n or 150
  UI:scheduleIn(.15,safe(function()
   if fn()then return done()end
   assert(n>0,"timed out in phase "..shared.phase)
   await(fn,done,n-1)
  end))
 end
 local function dismiss()
  for i=1,15 do local w=UI:getTopmostVisibleWidget();if not w or w==r.ui then break end;UI:close(w)end
 end
 local function action(view,needle)
  for _,row in ipairs(view.item_table or {})do
   if tostring(row.text):find(needle,1,true) and row.action then assert(not row.disabled,"disabled choice "..needle);UI:close(view);return row.action(view)end
  end
  error("missing choice "..needle)
 end
 require("readerxupdater").caFile=function()return assert(os.getenv("RX_REMOTE_CA"))end
 if shared.phase=="start" then
  UI:scheduleIn(1,safe(function()
   dismiss()
   local lx=assert(r.ui.libraryx);local repo=Repo.new();local ui=require("libraryui").new(lx,repo);lx.library_ui=ui
   assert(r:openSettings("library_network"));UI:forceRePaint()
   local v=r.settings_controller.view
   local hit
   local function find()for _,h in ipairs(v.hits)do if h.id=="remote_storage"then return h end end end
   hit=find();while not hit and v:frame().page<#v.pages do v:turn(1);UI:forceRePaint();hit=find()end
   assert(hit and hit.fn,"network storage settings item not visible")
   UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(hit.x+hit.w/2),y=math.floor(hit.y+hit.h/2)},time=require("ui/time").now()}));UI:forceRePaint()
   local choice=UI:getTopmostVisibleWidget()
   action(choice,"Добавить WebDAV")
   local d=UI:getTopmostVisibleWidget();assert(d.input_fields and #d.input_fields==4)
   d.input_fields[1]:setText("QA remote")
   d.input_fields[2]:setText(os.getenv("RX_REMOTE_DAV"))
   d.input_fields[3]:setText("qa")
   d.input_fields[4]:setText("synthetic-library-password")
   d.buttons[1][2].callback()
   await(function()local w=UI:getTopmostVisibleWidget();return w and w.title=="QA remote"end,function()
    local source=assert(R.sources(repo)[1]);assert(source.enabled and source.name=="QA remote")
    pass("native settings -> network storage -> add source with credentials")
    action(UI:getTopmostVisibleWidget(),"Обновить список файлов")
    await(function()return repo:countBooks()==2 end,function()
     local list=repo:listCatalogBooks();assert(#list==2)
     for _,b in ipairs(list)do assert(R.managed(b.path) and not lfs.attributes(b.path))end
     pass("native cancellable scan commits catalog without downloading books")
     dismiss();shared.path=list[1].path;shared.id=list[1].id;shared.other=list[2].path
     shared.phase="opened"
     ui:openBook(nil,list[1])
    end)
   end)
  end))
 elseif shared.phase=="opened" and r.ui.document.file==shared.path then
  UI:scheduleIn(1,safe(function()
   assert(lfs.attributes(shared.path,"mode")=="file" and not lfs.attributes(shared.other))
   local repo=Repo.new();assert(R.book(repo,shared.path).id==shared.id);repo.storage:close()
   pass("real ReaderUI opens downloaded file; one local book only")
   r.ui:handleEvent(E:new("GotoPage",r.ui.document:getPageCount()))
   r.ui.doc_settings:saveSetting("readerx_remote_qa_marker","retained reading annotation")
   r.ui.doc_settings:saveSetting("summary",{status="complete"})
   r.ui:saveSettings()
   assert(Doc:findSidecarFile(shared.path))
   shared.phase="closed"
   r.ui:onHome()
   await(function()
    local w=UI:getTopmostVisibleWidget()
    return w and type(w.text)=="string" and w.text:find("Книга прочитана",1,true)
   end,function()
    local w=UI:getTopmostVisibleWidget();assert(w.ok_callback);w.ok_callback();UI:close(w)
    await(function()return not lfs.attributes(shared.path)end,function()
     local repo=Repo.new();local b=assert(R.book(repo,shared.path))
     assert(b.id==shared.id and b.reading_status=="complete" and Doc:findSidecarFile(shared.path))
     pass("actual reader close offers removal; accepted copy deletion preserves catalog and sidecar")
     local fm=assert(require("apps/filemanager/filemanager").instance);local lx=assert(fm.libraryx)
     shared.phase="reopened"
     require("libraryui").new(lx,repo):openBook(nil,b)
    end)
   end)
  end))
 elseif shared.phase=="reopened" and r.ui.document.file==shared.path then
  UI:scheduleIn(1,safe(function()
   assert(r.ui.doc_settings:readSetting("readerx_remote_qa_marker")=="retained reading annotation")
   assert(lfs.attributes(shared.path,"mode")=="file" and not lfs.attributes(shared.other))
   pass("real ReaderUI re-downloads same edition and restores retained document settings")
   stop()
  end))
 end
end
