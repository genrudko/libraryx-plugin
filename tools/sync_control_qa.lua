return function(plugin,base)
 local UI=require("ui/uimanager");local Event=require("ui/event");local Geom=require("ui/geometry")
 local Device=require("device");local Network=require("ui/network/manager");local time=require("ui/time")
 local z=plugin.zones;local r=plugin.ui;local c=plugin.sync_control
 local f=assert(io.open(base.."/sync-control.log","w"));local n=0
 local function pass(msg) n=n+1;f:write("PASS ",msg,"\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function await(fn,cont,count) later(.15,function() if fn() then cont() elseif (count or 0)<100 then await(fn,cont,(count or 0)+1) else error("timeout "..tostring(plugin:syncState())) end end) end
 local function top() return UI:getTopmostVisibleWidget() end
 local function closeModals() for i=1,8 do local t=top();if not t or t==r then break end;UI:close(t) end end
 local function mode(m) local h=assert(io.open("/tmp/readerx-sync-fixture-mode","w"));h:write(m);h:close() end
 local function invoke(a)
  z:_quickPanel();local p=top();assert(p.name=="readerx_quick_panel")
  for _,cell in ipairs(p.layout.cells) do if cell.action==a then
   assert(cell.enabled,a.." disabled")
   UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=math.floor(cell.x+cell.w/2),y=math.floor(cell.y+cell.h/2)},time=time.now()}))
   return
  end end
  error("missing "..a)
 end
 later(.9,function()
  closeModals()
  local p=assert(r["deluxe-sync"],"original client absent")
  local b=assert(plugin.sync_bridge,"bridge absent")
  assert(b.owner==p)
  p.store.data.servers={{id="rx-test",name="Loopback QA",url="http://127.0.0.1:18879",username="test-only",userkey="test-only",
   enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}}
  p.store.data.settings.auto_sync=true;p.queue.items={};p.store:flush();p.queue:save()
  local radio=false;local online=false;local enabled,disabled=0,0
  local devraw=rawget(Device,"hasWifiToggle");local raw={}
  for _,k in ipairs{"isWifiOn","isOnline","enableWifi","disableWifi"} do raw[k]=rawget(Network,k) end
  Device.hasWifiToggle=function() return true end
  Network.isWifiOn=function() return radio end
  Network.isOnline=function() return online end
  Network.enableWifi=function(_,cb)
   enabled=enabled+1;radio=true
   UI:scheduleIn(.3,function()
    online=true;Network:setWifiState(true);Network:setConnectionState(true)
    -- real event reaches the original controller; scoped hook suppresses auto pull
    UI:broadcastEvent(Event:new("NetworkConnected"))
    cb()
   end)
   return true
  end
  Network.disableWifi=function()
   disabled=disabled+1;radio=false;online=false;Network:setWifiState(false);Network:setConnectionState(false)
   UI:broadcastEvent(Event:new("NetworkDisconnected"))
  end
  local notices={}
  c.notify=function(...) notices[#notices+1]={...} end
  mode("ok")
  plugin:setSyncInterval(1)
  assert(c.timer and plugin.sync_interval==1 and G_reader_settings:readSetting("readerx_sync_interval")==1)
  pass("real ReaderX interval setting saved; timer armed")
  local seq=b.seq
  r:handleEvent(Event:new("GotoPage",10))
  later(.3,function()
   assert(not c:periodic() and b.seq==seq and enabled==0)
   pass("offline interval does not turn on Wi-Fi")
   z:_setQuickMenu{version=3,rows={{"energy_sync_progress","rotate_180"}}}
   assert(z:_quickAvailable("energy_sync_progress"))
   invoke("energy_sync_progress")
   assert(enabled==1 and disabled==0 and b.seq==seq)
   pass("real quick-panel energy button starts radio session without early push")
   await(function() return b.seq>seq end,function()
    assert(disabled==0 and c.energy)
    pass("actual HTTP request begins only after connection")
    await(function() return #notices==1 and disabled==1 end,function()
     assert(notices[1][1] and notices[1][2]==1 and notices[1][3]==1 and b:allSent(c:position()))
     pass("HTTP 200 received before radio switched off")
     assert(not radio and not c.energy)
     radio=true;online=true
     assert(not c:periodic(),"unchanged position should not be sent")
     pass("unchanged position skipped")
     r:handleEvent(Event:new("GotoPage",11))
     later(.25,function()
      local before=b.seq
      assert(c:periodic() and b.seq>before)
      assert(not c:periodic())
      await(function() return b:allSent(c:position()) and not b:isBusy() end,function()
       assert(radio and disabled==1)
       pass("periodic changed position sent online; Wi-Fi left alone")
       p.store.data.settings.auto_sync=false
       r:handleEvent(Event:new("GotoPage",12))
       later(.25,function()
        assert(not c:periodic())
        pass("Deluxe-Sync auto-sync off suppresses periodic sending")
        mode("unauthorized")
        invoke("energy_sync_progress")
        await(function() return #notices==2 end,function()
         assert(not notices[2][1] and disabled==1 and radio)
         pass("HTTP 401 not marked successful, existing Wi-Fi preserved")
         mode("error");radio=false;online=false
         invoke("energy_sync_progress")
         await(function() return #notices==3 and disabled==2 end,function()
          assert(not notices[3][1] and #p.queue:list()>0 and not radio)
          pass("HTTP failure queues through Deluxe-Sync, temporary radio restored")
          p:cancelQueueRetry()
          plugin:setSyncInterval(0);assert(not c.timer)
          pass("zero interval stops timer")
          Device.hasWifiToggle=devraw;for k,v in pairs(raw) do Network[k]=v end
          p.store.data.servers={};p.store:flush()
          f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0)
         end)
        end)
       end)
      end)
     end)
    end)
   end)
  end)
 end)
end
