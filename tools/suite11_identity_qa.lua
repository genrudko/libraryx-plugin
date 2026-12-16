return function(r,base)
 local UI=require("ui/uimanager")
 local Device=require("device")
 local Event=require("ui/event")
 local Network=require("ui/network/manager")
 local JSON=require("json")
 local phase=assert(os.getenv("RX21_PHASE"))
 local shared=assert(os.getenv("RX21_SHARED"))
 local f=assert(io.open(base.."/device-identity-"..phase..".log","w"))
 local n=0
 local function pass(msg)n=n+1;f:write("PASS ",msg,"\n");f:flush()end
 local function later(t,fn)UI:scheduleIn(t,function()
  local ok,err=xpcall(fn,debug.traceback)
  if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1)end
 end)end
 local function await(fn,cont,k)
  later(.2,function() if fn()then cont()elseif (k or 0)<85 then await(fn,cont,(k or 0)+1)else error("timeout: "..tostring(r:syncState()))end end)
 end
 local function top()return UI:getTopmostVisibleWidget()end
 local function closeModals()
  for i=1,10 do local w=top();if not w or w==r.ui then break end;UI:close(w)end
 end
 local function mode(m)local h=assert(io.open(shared.."/mode","w"));h:write(m);h:close()end
 local function readJSON(path)local h=io.open(path,"r");if not h then return {} end;local s=h:read("*a");h:close();return JSON.decode(s)end
 local function rows()return readJSON(shared.."/records.json")end
 local function record(id,name)for _,row in ipairs(rows())do if row.device_id==id and row.device==name then return row end end end
 local function hasText(root,needle)
  local visited={}
  local function walk(v,depth)
   if type(v)~="table" or visited[v] or depth>14 then return false end
   visited[v]=true
   for k,x in pairs(v)do
    if type(x)=="string" and (k=="text" or k=="label" or k=="title") and x:find(needle,1,true)then return true end
    if type(x)=="table" and k~="ui" and k~="parent" and k~="show_parent" and k~="owner" and k~="controller" and walk(x,depth+1)then return true end
   end
   return false
  end
  return walk(root,0)
 end
 local function shot(name) UI:setDirty("all","ui");UI:forceRePaint();Device.screen:shot(base.."/reports/"..name..".png") end
 local function finish()f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0)end
 local p,v
 local function journal(state)
  for _,row in ipairs(assert(r.sync_journal):history()) do if row.state==state and row.http==200 then return row end end
  error("missing actual HTTP journal entry: "..state)
 end
 local function goRow(id)
  for _,row in ipairs(v.model.rows)do if row.id==id then assert(row.action,id);row.action();UI:forceRePaint();return row end end
  error("missing row "..id)
 end
 local function nameUI(name)
  assert(r:openSettings("sync"));v=assert(r.settings_controller.view)
  assert(v:frame().route=="sync")
  goRow("device_name")
  local d=top();assert(d~=v and d.setInputText,"input dialog absent")
  d:setInputText(name)
  assert(d.buttons[1][2].callback);d.buttons[1][2].callback()
  assert(G_reader_settings:readSetting("readerx_device_name")==name)
  assert(UI:isWidgetShown(v) and v:frame().route=="sync")
  shot(phase.."-settings")
  r.settings_controller:forceClose()
  assert(p:getReaderXDeviceName()==name)
 end
 later(.8,function()
  closeModals()
  p=assert(r.ui["deluxe-sync"]);assert(not p.init_error,p.init_error)
  assert(r.sync_bridge and r.sync_bridge.owner==p)
  local id=assert(p.store.data.device_id)
  local native=assert(G_reader_settings:readSetting("device_id"))
  p.store.data.servers={{id="rx-test",name="CrossPoint QA",url="http://127.0.0.1:18881",username="test-only",userkey="test-only",
   enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}}
  p.store.data.settings.auto_sync=false;p.store:flush();p.queue.items={};p.queue:save()
  local name=phase=="A" and "Kindle PW5" or "Onyx Edison"
  if phase=="B-restart" then
   assert(p:getReaderXDeviceName()=="Onyx Edison")
   assert(require("readerxrestoreidentity").read(p.store.settings_obj.file).data.device_id==id)
   assert(record(id,name));journal("received");journal("sent");pass("actual HTTP send and receive journal survived restart");pass("name and repaired Deluxe ID persisted after actual restart");finish();return
  end
  nameUI(name)
  assert(p.store.data.device_id==id and G_reader_settings:readSetting("device_id")==native)
  local reg=p:getDeviceRegistrationPayload()
  assert(reg.display_name==name and reg.model==tostring(Device.model) and reg.legacy_device_id==id)
  local parser=require("readerxrestoreidentity")
  assert(parser.read(G_reader_settings.file).device_id==native and parser.read(p.store.settings_obj.file).data.device_id==id)
  pass("actual settings input, persisted name, model retained, IDs unchanged, real settings parse")
  if phase=="A"then
   mode("ok");r.ui:handleEvent(Event:new("GotoPage",10))
   later(.3,function()
    p:pushAll(false)
    await(function()return record(id,name) and r:syncState()=="sync_sent" end,function()
     assert(journal("sent").percent~=nil);pass("actual HTTP send recorded with progress");pass("direct HTTP push contains selected name and ID")
     local srv=p.store.data.servers[1];srv.metadata_enabled=true;srv.capabilities.metadata_compatible=nil
     mode("metadata-fallback");r.ui:handleEvent(Event:new("GotoPage",11))
     later(.3,function()
      p:pushAll(false)
      await(function()return r:syncState()=="sync_sent" and srv.capabilities.metadata_compatible==false end,function()
       pass("metadata fallback preserves device fields")
       mode("ok");srv.metadata_enabled=false
       p.store.data.settings.auto_sync=true
       local raw=rawget(Network,"isOnline");Network.isOnline=function()return false end
       r.ui:handleEvent(Event:new("GotoPage",12))
       p:autoSyncPush();Network.isOnline=raw;p.store.data.settings.auto_sync=false
       assert(p.queue:count()==1)
       local item=p.queue:list()[1];assert(item.payload.device==name and item.payload.device_id==id)
       pass("automatic offline enqueue retains device name and ID")
       p:cancelQueueRetry();p:retryQueue(false,nil,"manual")
       await(function()return p.queue:count()==0 and r:syncState()=="sync_sent"end,function()
        assert(record(id,name));pass("real queued HTTP retry sent same name and ID")
        local h=assert(io.open(shared.."/A-id","w"));h:write(id);h:close()
        finish()
       end)
      end)
     end)
    end)
   end)
  else
   local h=assert(io.open(shared.."/A-id","r"));local aid=h:read("*a");h:close()
   assert(id~=aid)
   p:pullAll(true)
   await(function()return p.pull_dialog and UI:isWidgetShown(p.pull_dialog)end,function()
    assert(p.last_pull_results[1].device=="Kindle PW5" and p.last_pull_results[1].device_id==aid)
    assert(hasText(p.pull_dialog,"Kindle PW5") and hasText(p.pull_dialog,"Onyx Edison") and hasText(p.pull_dialog,"CrossPoint QA"),"source/local/server label missing")
    assert(journal("received").percent~=nil);pass("actual HTTP receive recorded with progress");shot("B-pull");pass("second device reads first device name and sees actual source in native pull dialog")
    local group=require("Resolver").group(p.last_pull_results)[1]
    UI:close(p.pull_dialog);p:previewRemotePosition(group)
    await(function()return p.preview_dialog and UI:isWidgetShown(p.preview_dialog)end,function()
     assert(hasText(p.preview_dialog,"Kindle PW5") and hasText(p.preview_dialog,"Onyx Edison"))
     shot("B-preview");pass("preview names original local and remote device")
     UI:close(p.preview_dialog);p:restorePreviewAndUpdateSelected()
     await(function()return record(id,name) and not (r.sync_bridge and r.sync_bridge:isBusy())end,function()
      assert(record(aid,"Kindle PW5"));pass("preview restore sends local name; two distinct server device records")
      closeModals()
      assert(r:openSettings("sync"));v=r.settings_controller.view;goRow("device_ids")
      assert(v:frame().route=="device_ids")
      shot("B-ids")
      goRow("split_deluxe_id")
      local c=top();assert(type(c.ok_callback)=="function","confirmation absent")
      c.ok_callback();UI:close(c)
      local newid=p.store.data.device_id
      assert(newid~=id and #newid==32 and G_reader_settings:readSetting("device_id")==native)
      assert(parser.read(p.store.settings_obj.file).data.device_id==newid)
      closeModals();r.settings_controller:forceClose()
      pass("explicit ID repair persisted; native KOReader identity unchanged")
      p:pushAll(false)
      await(function()return record(newid,name) and r:syncState()=="sync_sent"end,function()
       assert(record(aid,"Kindle PW5") and record(id,name))
       pass("new ID creates separate row without erasing old records");finish()
      end)
     end)
    end)
   end)
  end
 end)
end
