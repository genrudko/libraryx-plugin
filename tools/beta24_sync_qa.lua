return function(r,base)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry");local D=require("device")
 local N=require("ui/network/manager");local json=require("json")
 local p=assert(r.ui["deluxe-sync"]);local b=assert(r.sync_bridge);local c=r.sync_control
 local f=assert(io.open(base.."/sync24.log","w"));local n=0
 local function pass(s)n=n+1;f:write("PASS "..s.."\n");f:flush()end
 local function stop(err)if err then f:write("FAIL "..tostring(err).."\n")else f:write("PASS TOTAL "..n.."\n")end;f:close();UI:quit(err and 1 or 0)end
 local function later(t,fn)UI:scheduleIn(t,function()local ok,err=xpcall(fn,debug.traceback);if not ok then stop(err)end end)end
 local function await(fn,cont,count)later(.15,function()if fn()then cont()elseif (count or 0)<100 then await(fn,cont,(count or 0)+1)else error("timed out")end end)end
 local function write(name,row)local h=assert(io.open(base.."/"..name..".json","w"));h:write(json.encode(row));h:close()end
 local function page(n)r.ui:handleEvent(E:new("GotoPage",n));local xp,pct=p:getCurrentProgress();return{progress=xp,percentage=pct,timestamp=1}end
 local function current()return r.ui.rolling.current_page end
 later(1,function()
  for i=1,8 do if UI:getTopmostVisibleWidget()==r.ui then break end;UI:close(UI:getTopmostVisibleWidget())end
  local h=assert(io.open(base.."/sync-ports"));local a,bport=h:read("*n","*n");h:close()
  local function server(id,port)return{id=id,name="QA "..id,url="http://127.0.0.1:"..port,username="qa",userkey="qa",enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}end
  p.store.data.servers={server("a",a),server("b",bport)};p.store.data.settings.auto_sync=false
  p.store.data.settings.sync_forward="prompt";p.store.data.settings.sync_backward="never";p.store:flush()
  r:setSyncInterval(0);r:setEnergySyncMode("quiet")
  local far=page(50);local near=page(25);near.timestamp=999999;page(10)
  assert(current()==10 and far.progress~=near.progress)
  write("a",far);write("b",near)
  local radio=true;local disabled=0
  D.hasWifiToggle=function()return true end;D.isKindle=function()return true end;D.hasWifiRestore=function()return true end
  N.isWifiOn=function()return radio end;N.isOnline=function()return radio end
  N.restoreWifiAsync=function()radio=true end;N.scheduleConnectivityCheck=function(_,cb)cb()end
  N.disableWifi=function()radio=false;disabled=disabled+1 end
  local shown=0;local old=UI.show
  UI.show=function(self,w,...)shown=shown+1;return old(self,w,...)end
  r.zones:_setQuickMenu({version=3,rows={{"energy_sync_pull"}},size=72,icon=55,align="center",anchor="center"})
  local function invoke()
   radio=true
   local count=shown
   r.zones:_quickPanel();local panel=UI:getTopmostVisibleWidget();assert(panel.name=="readerx_quick_panel")
   for _,cell in ipairs(panel.layout.cells)do if cell.action=="energy_sync_pull"then
    assert(cell.enabled);UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(cell.x+cell.w/2),y=math.floor(cell.y+cell.h/2)},time=require("ui/time").now()}));return count+1
   end end;error("quick button missing")
  end
  local show_before=invoke()
  await(function()return disabled==1 end,function()
   assert(current()==50,"expected far page 50, got "..current())
   assert(b.last_quiet_pull=="applied" and not b.deferred_pull and shown==show_before and not radio)
   assert(#r.sync_journal:checkpoints()>0)
   pass("real quick button: older far XPointer beats newer nearer; no dialog; radio off after jump; undo checkpoint")
   page(65);show_before=invoke()
   await(function()return disabled==2 end,function()
    assert(current()==65 and b.last_quiet_pull=="not_ahead" and shown==show_before)
    pass("local farther: no rollback despite remote timestamp")
    page(10);write("a",{progress="invalid-xpointer",percentage=.72,timestamp=3});write("b",near);show_before=invoke()
    await(function()return disabled==3 end,function()
     local expected=math.floor(r.ui.document:getPageCount()*.72)
     assert(current()==expected,"portable target mismatch "..current().." expected "..expected)
     assert(b.last_quiet_pull=="applied" and shown==show_before)
     pass("invalid exact pointer falls back to validated fractional progress")
     page(10);write("a",{progress="invalid",percentage=7});write("b",{_status=401});show_before=invoke()
     await(function()return not c.energy and b.last_quiet_pull=="no_valid_position" end,function()
      assert(disabled==3 and radio and current()==10 and b.last_quiet_pull=="no_valid_position" and r:syncState()=="sync_error" and shown==show_before)
      pass("invalid or unauthorized results do not move reader; indicator error")
      write("a",far);write("b",near);radio=true
      local done=false
      assert(c:push(function()done=true end,"pull",true));b:cancelPush("qa_cancel")
      await(function()return done and not p.auto_pull_in_flight and not next(b.pending)end,function()
       assert(current()==10)
       pass("cancelled asynchronous pull does not apply late result")
       r:setEnergySyncMode("normal");radio=true
       assert(r:energySync("pull"))
       await(function()return disabled==4 and UI:getTopmostVisibleWidget()~=r.ui end,function()
        assert(current()==10 and shown>show_before)
        assert(not io.open(base.."/unexpected-put","r"))
        pass("ordinary receive retains native result card; no unexpected server writes")
        stop()
       end)
      end)
     end)
    end)
   end)
  end)
 end)
end
