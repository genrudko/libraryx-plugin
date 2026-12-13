return function(plugin,base)
 local UI=require("ui/uimanager");local Event=require("ui/event");local Geom=require("ui/geometry")
 local Device=require("device");local Network=require("ui/network/manager");local time=require("ui/time")
 local z=plugin.zones;local r=plugin.ui;local c=plugin.sync_control
 local f=assert(io.open(base.."/quiet-sync.log","w"));local n=0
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
  local quiet_wakes,quiet_checks=0,0
  local original_show=UI.show
  local shown=0
  UI.show=function(self,widget,...)
   shown=shown+1;return original_show(self,widget,...)
  end
  Device.isKindle=function() return true end
  Device.hasWifiRestore=function() return true end
  Network.restoreWifiAsync=function()
   quiet_wakes=quiet_wakes+1;radio=true
  end
  Network.scheduleConnectivityCheck=function(_,cb,widget)
   assert(not widget,"quiet connection created widget")
   quiet_checks=quiet_checks+1
   Network.pending_connectivity_check=true
   UI:scheduleIn(.3,function()
    online=true;Network:setWifiState(true);Network:setConnectionState(true)
    UI:broadcastEvent(Event:new("NetworkConnected"))
    cb()
    Network.pending_connectivity_check=false;Network.pending_connection=false
   end)
  end
  local olddisable=Network.disableWifi
  Network.disableWifi=function(...)
   Network.pending_connection=false;Network.pending_connectivity_check=false
   return olddisable(...)
  end
  c.notify=function(...) notices[#notices+1]={...} end
  mode("ok")
  plugin:setSyncInterval(1)
  plugin:setSyncWifiMode("temporary")
  assert(G_reader_settings:readSetting("readerx_sync_wifi_mode")=="temporary")
  pass("quiet mode persisted")
  local seq=b.seq
  r:handleEvent(Event:new("GotoPage",10))
  later(.3,function()
   local show_before=shown
   assert(c:periodic() and quiet_wakes==1 and quiet_checks==1 and enabled==0)
   assert(plugin:syncState()=="sync_busy")
   pass("periodic connection uses native restore not scanning dialog")
   await(function() return disabled==1 end,function()
    assert(b:allSent(c:position()) and not radio and #notices==0 and shown==show_before)
    pass("real HTTP confirmed before quiet radio off; no UI show")
    assert(not c:periodic() and quiet_wakes==1)
    pass("unchanged does not wake radio")
    radio=true;online=true
    r:handleEvent(Event:new("GotoPage",11))
    later(.25,function()
     assert(c:periodic())
     await(function() return b:allSent(c:position()) and not b:isBusy() end,function()
      assert(radio and disabled==1 and shown==show_before)
      pass("existing Wi-Fi stays on")
      radio=false;online=false;plugin:setSyncWifiMode("leave_on")
      r:handleEvent(Event:new("GotoPage",12))
      later(.25,function()
       assert(c:periodic() and quiet_wakes==2)
       await(function() return b:allSent(c:position()) and not b:isBusy() and not c.energy end,function()
        assert(radio and disabled==1 and shown==show_before)
        pass("leave-on success keeps radio")
        radio=false;online=false;mode("unauthorized")
        r:handleEvent(Event:new("GotoPage",13))
        later(.25,function()
         assert(c:periodic())
         await(function() return disabled==2 end,function()
          assert(not radio and plugin:syncState()=="sync_error" and shown==show_before and #notices==0)
          pass("quiet HTTP failure restores radio; footer only")
          plugin:setSyncInterval(0);assert(not c.timer)
          pass("zero interval stops scheduling")
          UI.show=original_show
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
