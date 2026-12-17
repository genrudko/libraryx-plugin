return function(r,base,library_only)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry")
 local lx=library_only and r or r.ui.libraryx;local host=lx.ui
 local C=require("readerxcloud");local K=require("readerxcloudcrypto");local B=require("readerxbackup");local roots=B.roots(lx)
 require("readerxupdater").caFile=function()return base.."/ca.pem" end
 -- Test-only explicit lack of crypto: opting out must still work.
 K.available=function()return false,"synthetic unavailable crypto backend"end
 local f=assert(io.open(base.."/cloud111-ui.log","w"));local n=0
 local function pass(s)n=n+1;f:write("PASS "..s.."\n");f:flush()end
 local function stop(err)if err then f:write("FAIL "..tostring(err).."\n")else f:write("PASS TOTAL "..n.."\n")end;f:close();UI:quit(err and 1 or 0)end
 local function later(t,fn)UI:scheduleIn(t,function()local ok,err=xpcall(fn,debug.traceback);if not ok then stop(err)end end)end
 local function await(fn,cont,count)later(.2,function()if fn()then cont()elseif (count or 0)<180 then await(fn,cont,(count or 0)+1)else error("timed out")end end)end
 local function top()return UI:getTopmostVisibleWidget()end
 local function paint()UI:forceRePaint()end
 local function ctrl()return library_only and lx.readerx_library_settings or r.settings_controller end
 local function v()return assert(ctrl().view)end
 local function find(id)
  local w=v();paint()
  local function scan()for _,h in ipairs(w.hits)do if h.id==id then return h end end end
  local h=scan()
  if not h then w:frame().anchor=nil;w:frame().page=1;w:refresh();paint();h=scan()
   while not h and w:frame().page<#w.pages do w:turn(1);paint();h=scan()end end
  return h
 end
 local function go(id)
  local h=find(id);assert(h and h.fn,"missing "..id.." on "..v():frame().route)
  UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(h.x+h.w/2),y=math.floor(h.y+h.h/2)},time=require("ui/time").now()}));paint()
 end
 local function form(values)
  local d=top();assert(d~=v() and d.input_fields and #d.input_fields==#values,"form not found")
  for i,value in ipairs(values)do d.input_fields[i]:setText(value)end
  d.buttons[1][2].callback();paint()
 end
 local function closeChild()if top()~=v()then UI:close(top());paint()end end
 local function shot(name)UI:setDirty("all","ui");paint();require("device").screen:shot(base.."/reports/"..name..".png")end
 local seen={}
 local P=require("readerxprogress");local open=P.open
 P.open=function(...)
  local d=open(...);local update=d.update
  d.update=function(self,phase,done,total,files,file_total)
   local before=self.signature
   update(self,phase,done,total,files,file_total)
   if self.signature~=before then
    local ratio=self.bar.percentage
    assert(type(ratio)=="number" and ratio>=0 and ratio<=1,"bad progress bar")
    if done and total and total>0 and done<=total then
     assert(math.abs(ratio-done/total)<1e-8,"bar not real byte fraction")
    end
    seen[phase]=seen[phase] or {}
    seen[phase][ratio==1 and "complete" or ratio>0 and "partial" or "start"]=true
    if (phase=="compress" or phase=="verify GET" or phase=="download GET") and ratio>0 and ratio<1 and not seen[phase].shot then
     seen[phase].shot=true;shot("progress-"..phase:gsub(" ","-"))
    end
   end
  end
  return d
 end
 local function finishOperation(cont)
  await(function()return not ctrl().cloud_running end,cont)
 end
 later(1,function()
  for i=1,8 do if top()==host then break end;UI:close(top())end
  if library_only then assert(require("readerxsettings").openLibrary(lx));go("cloud_backups")
  else assert(r:openSettings("maintenance"));go("cloud_backups")end
  local pwd="qa-test-password"
  go("cloud_config");form({assert(os.getenv("RX24_DAV")),"qa",pwd})
  C.forgetSession(roots);v():refresh()
  assert(C.load(roots).password==pwd and C.load(roots).remember_password and C.load(roots).encrypt==true)
  local h=find("cloud_compact");assert(not h or not h.fn,"encryption should fail closed until explicit opt-out")
  pass("WebDAV credentials automatically persist and encryption default remains on")
  go("cloud_encrypt");local d=top();assert(d~=v() and d.ok_callback,"opt-out confirmation absent")
  d.ok_callback();UI:close(d);v():refresh();paint()
  C.forgetSession(roots)
  assert(C.load(roots).password==pwd and C.load(roots).encrypt==false)
  assert(find("cloud_compact").fn and find("cloud_full").fn and find("cloud_local").fn)
  shot("plain-backup-menu")
  pass("explicit toggle off enables plain backup even without crypto; survives reload")
  go("cloud_test")
  assert(not top().input_fields,"unexpected WebDAV password prompt")
  finishOperation(function()
   assert(top()~=v() and top().text and top().text:find("WebDAV",1,true),"connection status absent")
   closeChild()
   go("cloud_compact");assert(not top().input_fields,"unexpected encryption or DAV prompt")
   finishOperation(function()
    assert(top()~=v() and top().text and top().text:find("settings-",1,true),tostring(top() and top().text))
    closeChild()
    local name=assert(B.listCompact(roots)[1]);local full
    pass("actual UI plaintext compact backup without any password prompt")
    go("cloud_full");assert(not top().input_fields,"unexpected prompt")
    finishOperation(function()
     full=assert(B.list(roots)[1]);assert(top()~=v() and top().text:find("koreader-",1,true))
     closeChild();os.remove(B.folder(roots).."/"..full)
     go("cloud_browse");assert(not top().input_fields)
     finishOperation(function()
      assert(v():frame().route=="cloud_remote")
      local index;for i,remote in ipairs(v():frame().args.names)do if remote==full then index=i end end;assert(index,"plain remote file not listed")
      shot("plain-cloud-list")
      go("cloud_download:"..index);assert(not top().input_fields)
      finishOperation(function()
       assert(v():frame().route=="full_restore" and v():frame().args.name==full,tostring(top() and top().text))
       assert(B.inspect(B.folder(roots).."/"..full))
       pass("actual UI full ZIP uploaded, listed, downloaded, checked and restore selection reached")
       go("back");go("back");assert(v():frame().route=="cloud_backups")
       local cfg=C.load(roots)
       C.save(roots,cfg.url,cfg.user,{password="wrong",encrypt=false});v():refresh()
       go("cloud_test")
       finishOperation(function()
        assert(top().text:find("401",1,true),tostring(top().text));closeChild()
        assert(C.load(roots).password==nil and C.load(roots).encrypt==false)
        go("cloud_test");form({pwd})
        finishOperation(function()
         assert(C.load(roots).password==pwd and C.load(roots).remember_password)
         closeChild();pass("only real 401 clears saved password; replacement persisted by one-entry form")
         assert(seen.compress and seen.compress.complete and seen.inspect and seen.inspect.complete,"missing real local compression/verification progress")
         assert(seen["verify GET"] and (seen["verify GET"].partial or seen["verify GET"].complete),"missing server readback progress")
         assert(seen["download GET"] and (seen["download GET"].partial or seen["download GET"].complete),"missing download byte progress")
         assert(seen["upload response"],"missing server response wait phase")
         pass("native modal shows true local and cloud byte fractions, server response wait, verification and download")
         stop()
        end)
       end)
      end)
     end)
    end)
   end)
  end)
 end)
end
