return function(r,base,library_only)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry");local D=require("device")
 local lx=library_only and r or r.ui.libraryx;local host=lx.ui
 local C=require("readerxcloud");local B=require("readerxbackup");local roots=B.roots(lx)
 require("readerxupdater").caFile=function()return base.."/ca.pem" end
 local f=assert(io.open(base.."/cloud-ui.log","w"));local n=0
 local function pass(s)n=n+1;f:write("PASS "..s.."\n");f:flush()end
 local function stop(err)if err then f:write("FAIL "..tostring(err).."\n")else f:write("PASS TOTAL "..n.."\n")end;f:close();UI:quit(err and 1 or 0)end
 local function later(t,fn)UI:scheduleIn(t,function()local ok,err=xpcall(fn,debug.traceback);if not ok then stop(err)end end)end
 local function await(fn,cont,count)later(.2,function()if fn()then cont()elseif (count or 0)<150 then await(fn,cont,(count or 0)+1)else error("timed out")end end)end
 local function top()return UI:getTopmostVisibleWidget()end
 local function paint()UI:forceRePaint()end
 local function ctrl()return library_only and lx.readerx_library_settings or r.settings_controller end
 local function v()return assert(ctrl().view)end
 local function go(id)
  local w=v();paint()
  local function find()for _,h in ipairs(w.hits)do if h.id==id then return h end end end
  local h=find()
  if not h then w:frame().anchor=nil;w:frame().page=1;w:refresh();paint();h=find()
   while not h and w:frame().page<#w.pages do w:turn(1);paint();h=find()end end
  assert(h and h.fn,"missing "..id.." on "..w:frame().route)
  UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(h.x+h.w/2),y=math.floor(h.y+h.h/2)},time=require("ui/time").now()}));paint()
 end
 local function form(values)
  local d=top();assert(d~=v() and d.input_fields and #d.input_fields==#values,"form not found")
  for i,value in ipairs(values)do d.input_fields[i]:setText(value)end
  d.buttons[1][2].callback();paint()
 end
 local function closeChild()if top()~=v()then UI:close(top());paint()end end
 local function shot(name)UI:setDirty("all","ui");paint();D.screen:shot(base.."/reports/"..name..".png")end
 later(1,function()
  for i=1,8 do if top()==host then break end;UI:close(top())end
  if library_only then
   assert(require("readerxsettings").openLibrary(lx));go("cloud_backups")
  else
   assert(r:openSettings("maintenance"));go("cloud_backups")
  end
  assert(v():frame().route=="cloud_backups")
  go("cloud_config");form({assert(os.getenv("RX24_DAV")),"qa","qa-test-password"})
  assert(C.load(roots));shot("cloud-menu")
  go("help");assert(v():frame().args.topic=="cloud");go("back")
  pass("cloud menu, endpoint form and contextual help through actual taps")
  local key="QA phrase, synthetic only";local pwd="qa-test-password"
  go("cloud_key");form({key,key})
  assert(C.load(roots).password==pwd and C.load(roots).key==key)
  go("cloud_test")
  await(function()return not ctrl().cloud_running end,function()
   assert(top()~=v() and top().text and top().text:find("WebDAV",1,true),"test result missing")
   closeChild();pass("connection check uses configured session password")
   go("cloud_compact")
  await(function()return not ctrl().cloud_running end,function()
   assert(#B.listCompact(roots)==1,"compact local archive absent")
   assert(top()~=v() and top().text and top().text:find("settings-",1,true),"compact upload result missing")
   closeChild();pass("compact cloud create via real encrypted background transfer")
   if library_only then
    go("cloud_browse")
    await(function()return not ctrl().cloud_running end,function()
     assert(v():frame().route=="cloud_remote");go("cloud_download:1")
     await(function()return not ctrl().cloud_running end,function()
      assert(v():frame().route=="full_restore");pass("FileManager without document: cloud list and verified download to restore screen");stop()
     end)
    end)
    return
   end
   go("cloud_full")
   await(function()return not ctrl().cloud_running end,function()
    assert(#B.list(roots)==1,"full local archive absent: "..tostring(top() and top().text))
    assert(top()~=v() and top().text and top().text:find("koreader-",1,true),"full upload result missing")
    closeChild();pass("full cloud backup via actual UI, including installed plugins and fonts")
    local full=B.list(roots)[1];os.remove(B.folder(roots).."/"..full)
    go("cloud_browse")
    await(function()return not ctrl().cloud_running end,function()
     assert(v():frame().route=="cloud_remote");shot("cloud-remote")
     local index;for i,name in ipairs(v():frame().args.names)do if name==full..".rxcloud" then index=i end end;assert(index)
     go("cloud_download:"..index)
     await(function()return not ctrl().cloud_running end,function()
      assert(v():frame().route=="full_restore" and v():frame().args.name==full)
      assert(B.inspect(B.folder(roots).."/"..full));shot("cloud-restore")
      pass("cloud full archive downloaded, decrypted and inspected; native restore mode selection")
      stop()
     end)
    end)
   end)
  end)
  end)
 end)
end
