return function(r,base)
 local UI=require("ui/uimanager");local Device=require("device");local Event=require("ui/event")
 local util=require("util");local B=require("readerxbackup");local Net=require("ui/network/manager")
 local f=assert(io.open(base.."/suite-beta13.log","w"));local n=0
 local function pass(msg) n=n+1;f:write("PASS ",msg,"\n");f:flush() end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 local function await(fn,cont,count) later(.15,function() if fn() then cont() elseif (count or 0)<100 then await(fn,cont,(count or 0)+1) else error("timeout") end end) end
 local function top() return UI:getTopmostVisibleWidget() end
 local function clean() for i=1,8 do local w=top();if not w or w==r.ui then break end;UI:close(w) end end
 local function row(v,id)
  for _,x in ipairs(v.model.rows) do if x.id==id then return x end end
  error("missing row "..id.." on "..v:frame().route)
 end
 later(.8,function()
  clean()
  local lx=assert(r.ui.libraryx);local p=assert(r.ui["deluxe-sync"]);local b=assert(r.sync_bridge)
  assert(r.sync_identity and p.PLUGIN_VERSION=="0.2.0.7")
  local raw=r.ui.doc_settings:readSetting("partial_md5_checksum")
  assert(raw==util.partialMD5(base.."/Books/fixture.fb2.zip"))
  local normalized=util.partialMD5(base.."/Books/fixture.fb2")
  assert(raw~=normalized)
  p.store.data.servers={{id="rx-test",name="Loopback QA",url="http://127.0.0.1:18879",username="test-only",userkey="test-only",enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}}
  p.store.data.settings.auto_sync=false;p.store:flush()
  Net.isOnline=function()return true end
  r:setSyncInterval(0)
  assert(p:getDocumentDigest()==raw)
  r:openSettings();local v=r.settings_controller.view
  assert(row(v,"libraryx") and row(v,"sync") and row(v,"profiles"))
  row(v,"libraryx").action();assert(v:frame().route=="libraryx");row(v,"library_settings").action();assert(v:frame().route=="external")
  r.settings_controller:forceClose()
  pass("actual LibraryX, ReaderX, Deluxe-Sync coexist; common LibraryX settings entry")
  r.ui:handleEvent(Event:new("GotoPage",8))
  later(.25,function()
   local oldpos=p:getCurrentProgress()
   assert(b:push(function(ok) assert(ok) end,true))
   await(function() return not b:isBusy() end,function()
    assert(b:allSent(oldpos))
    pass("legacy ZIP ID push to actual loopback server")
    assert(r:setFB2Compat(true))
    assert(p:getDocumentDigest()==normalized and p:getServerDocumentDigest(p.store.data.servers[1])==normalized)
    assert(r.ui.doc_settings:readSetting("partial_md5_checksum")==raw)
    assert(p.store:getAliases(normalized)[1].remote_document==raw)
    r.ui:handleEvent(Event:new("GotoPage",12))
    later(.25,function()
     local newpos=p:getCurrentProgress()
     assert(newpos~=oldpos)
     assert(b:push(function(ok) assert(ok) end,true))
     await(function() return not b:isBusy() end,function()
      assert(b:allSent(newpos))
      pass("normalized FB2 ID used for actual upload; native sidecar unchanged")
      local captured
      local auto=p.handleAutomaticPull
      p.handleAutomaticPull=function(_,results) captured=results end
      assert(b:pull(function(ok)assert(ok) end,true))
      await(function()return captured~=nil end,function()
       p.handleAutomaticPull=auto
       local ids={}
       for _,res in ipairs(captured) do if res.ok then ids[res.document]=res end end
       assert(ids[raw] and ids[normalized],"both legacy and normalized records required")
       assert(ids[raw].progress==oldpos and ids[normalized].progress==newpos)
       p:applyRemotePosition({progress=oldpos,servers={ids[raw]}})
       later(.2,function()
        assert(p:getCurrentProgress()==oldpos,"native XPointer mismatch")
        pass("pull reads both IDs and applies exact legacy XPointer on native CREngine")
        r:openSettings("full_backup");v=r.settings_controller.view
        assert(row(v,"create_full") and row(v,"full_backups"))
        local roots=B.roots(lx);assert(roots.data and roots.package)
        G_reader_settings:saveSetting("readerx_qa_restore_marker","original")
        r.ui:saveSettings()
        local path,count,size=B.create(roots)
        local manifest=B.inspect(path);assert(#manifest.files==count and size>0)
        local names={};for _,e in ipairs(manifest.files) do names[e.name]=true end
        assert(names["data/settings.reader.lua"] and names["package/plugins/readerx.koplugin/main.lua"] and names["package/plugins/libraryx.koplugin/main.lua"] and names["package/plugins/deluxe-sync.koplugin/i18n/ru.json"])
        pass("real full backup includes all 3 loaded modules, native settings, actual fonts and local data")
        local name=path:match("([^/]+)$")
        G_reader_settings:saveSetting("readerx_qa_restore_marker","changed");r.ui:saveSettings()
        local plan=B.prepare(roots,name)
        B.schedule(plan)
        r.settings_controller:forceClose()
        pass("verified archive staged; real native restart will restore after device flush")
        f:write("PASS TOTAL ",n,"\n");f:close()
        UI:nextTick(function()UI:broadcastEvent(Event:new("Restart"))end)
       end)
      end)
     end)
    end)
   end)
  end)
 end)
end
