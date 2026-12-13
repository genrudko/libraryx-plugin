return function(plugin,base)
 local UI=require("ui/uimanager"); local Event=require("ui/event")
 local Device=require("device"); local Screen=Device.screen
 local Network=require("ui/network/manager")
 local Geom=require("ui/geometry");local time=require("ui/time")
 local z=plugin.zones;local r=plugin.ui;local f=assert(io.open(base.."/deluxe-sync-qa.log","w"))
 local n=0
 local function pass(msg) n=n+1;f:write("PASS ",msg,"\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function await(fn,cont,count)
  later(.25,function()
   if fn() then cont() elseif (count or 0)<60 then await(fn,cont,(count or 0)+1) else error("timeout waiting for condition; state="..tostring(plugin:syncState())) end
  end)
 end
 local function top() return UI:getTopmostVisibleWidget() end
 local function tap(x,y)
  UI:sendEvent(Event:new("Gesture",{ges="tap",pos=Geom:new{x=math.floor(x),y=math.floor(y)},time=time.now()}))
 end
 local function invoke(a)
  z:_quickPanel()
  local p=top();assert(p.name=="readerx_quick_panel")
  for _,c in ipairs(p.layout.cells) do if c.action==a then assert(c.enabled,a.." disabled");tap(c.x+c.w/2,c.y+c.h/2);return end end
  error("missing action "..a)
 end
 local function closeModals()
  for i=1,5 do local t=top();if t==r or not t then break end;UI:close(t) end
 end
 local function setMode(mode)
  local m=assert(io.open("/tmp/readerx-sync-fixture-mode","w"));m:write(mode);m:close()
 end
 local function shot(name) UI:setDirty(r,"ui");UI:forceRePaint();Screen:shot(base.."/reports/"..name..".png") end
 later(.8,function()
  closeModals()
  local p=assert(r["deluxe-sync"],"original Deluxe-Sync not loaded")
  assert(not p.init_error,p.init_error)
  assert(plugin.sync_bridge and plugin.sync_bridge.owner==p)
  assert(require("I18N").getLanguage()=="ru")
  assert(require("I18N").translate("Push progress to all")=="Отправить прогресс на все серверы")
  assert(require("I18N").translate("Unknown server error")=="Неизвестная ошибка сервера")
  pass("original plugin loaded and Russian catalog selected")
  p.store.data.servers={{id="rx-test",name="Loopback QA",url="http://127.0.0.1:18879",username="test-only",userkey="test-only",
   enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}}
  p.store.data.settings.auto_sync=false
  p.queue.items={}
  p.store:flush()
  p.queue:save()
  z:_setQuickMenu({version=3,rows={{"deluxe_push","deluxe_pull","deluxe_auto"}},size=70,icon=49})
  assert(z:_quickAvailable("deluxe_push"),"push unavailable: "..tostring(p:canManualSync()))
  assert(z:_quickAvailable("deluxe_pull"),"pull unavailable")
  assert(z:_quickAvailable("deluxe_auto"),"auto unavailable")
  z:_quickPanel();shot("beta7-deluxe-actions");UI:close(top())
  pass("three assignable Deluxe-Sync icons enabled")
  assert(plugin:syncState()=="sync_idle")
  r:handleEvent(Event:new("GotoPage",10))
  later(.3,function()
   setMode("ok")
   invoke("deluxe_push")
   assert(plugin:syncState()=="sync_busy")
   pass("real quick-panel push starts HTTP request")
   await(function() return plugin:syncState()=="sync_sent" end,function()
    closeModals()
    pass("HTTP 200 confirms current position sent")
    -- Simulate only radio and battery presence for visual test on SDL.
    local rawWifi=rawget(Device,"hasWifiToggle");local rawBattery=rawget(Device,"hasBattery");local rawPower=rawget(Device,"getPowerDevice")
    local wifi,conn=Network:getWifiState(),Network:getConnectionState()
    Device.hasWifiToggle=function() return true end;Device.hasBattery=function() return true end
    Device.getPowerDevice=function() return {getCapacity=function() return 98 end} end
    Network:setWifiState(true);Network:setConnectionState(true)
    assert(plugin:wifiState()=="wifi_on");shot("beta7-footer-sent-wifi")
    Network:setConnectionState(false);assert(plugin:wifiState()=="wifi_wait");shot("beta7-footer-wifi-wait")
    Network:setWifiState(false);assert(plugin:wifiState()=="wifi_off");shot("beta7-footer-wifi-off")
    Device.hasWifiToggle=rawWifi;Device.hasBattery=rawBattery;Device.getPowerDevice=rawPower
    Network:setWifiState(wifi);Network:setConnectionState(conn)
    pass("three radio states and footer icons render (simulated hardware)")
    r:handleEvent(Event:new("GotoPage",11))
    later(.25,function()
     assert(plugin:syncState()=="sync_dirty")
     pass("changed local position no longer marked sent")
     invoke("deluxe_pull")
     await(function() return plugin:syncState()=="sync_received" end,function()
      pass("remote record fetched; not marked applied")
      closeModals()
      assert(r.rolling.current_page==11)
      setMode("empty");invoke("deluxe_pull")
      await(function() return plugin:syncState()=="sync_empty" end,function()
       closeModals();pass("empty server response distinguished")
       setMode("unauthorized");invoke("deluxe_push")
       await(function() return plugin:syncState()=="sync_error" end,function()
        closeModals();pass("HTTP 401 produces error")
        setMode("error");invoke("deluxe_push")
        await(function() return plugin:syncState()=="sync_queued" end,function()
         closeModals();pass("failed HTTP push enters original Deluxe-Sync queue")
         p:cancelQueueRetry()
         setMode("ok")
         p:retryQueue(false,nil,"manual")
         await(function() return plugin:syncState()=="sync_sent" end,function()
          assert(#p.queue:list()==0);closeModals()
          pass("original queue retry confirms sent")
          invoke("deluxe_auto")
          assert(p.store.data.settings.auto_sync==true)
          closeModals();invoke("deluxe_auto")
          assert(p.store.data.settings.auto_sync==false)
          closeModals();pass("toggle uses original auto-sync setting")
          plugin.show_sync=false;assert(plugin:syncState()==nil);plugin.show_sync=true
          plugin.show_wifi=false;assert(plugin:wifiState()==nil);plugin.show_wifi=true
          pass("indicators can be hidden independently")
          p.store.data.servers={};p.store:flush()
          assert(not z:_quickAvailable("deluxe_push"))
          plugin:detachSync();assert(plugin.sync_bridge==nil)
          pass("disabled action without enabled server; observer detached")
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
