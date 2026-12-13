return function(r,base)
 local UI=require("ui/uimanager");local Net=require("ui/network/manager");local U=require("readerxupdater")
 local lfs=require("libs/libkoreader-lfs")
 local f=assert(io.open(base.."/suite-update-qa.log","w"))
 local function pass(msg) f:write("PASS ",msg,"\n");f:flush() end
 local function row(v,id) for _,x in ipairs(v.model.rows) do if x.id==id then return x end end;error("missing "..id) end
 local function top() return UI:getTopmostVisibleWidget() end
 local function confirm()
  local d=top();assert(d.ok_callback,"missing native confirm");d.ok_callback();UI:close(d)
 end
 UI:scheduleIn(1,function()
  local ok,err=xpcall(function()
   for i=1,8 do if top()==r.ui then break end;UI:close(top()) end
   assert(r.ui.libraryx and r.ui["deluxe-sync"])
   local paths=U.paths(r.path)
   local rollback=os.getenv("READERX_QA_ROLLBACK")=="1"
   assert(G_reader_settings:readSetting("readerx_qa_update_marker")=="preserve")
   r:openSettings();local v=r.settings_controller.view
   row(v,"updates").action();assert(v:frame().route=="updates")
   if rollback then
    assert(U.hasRollback(paths))
    assert(not lfs.attributes(paths.root.."/readerx.koplugin/old-marker"))
    assert(U.report(paths):match("^OK"))
    pass("new suite starts with all modules and preserved native settings after real restart")
    row(v,"rollback_update").action();confirm()
    pass("rollback scheduled from actual settings screen")
   else
    local old=assert(io.open(paths.root.."/readerx.koplugin/old-marker","w"));old:write("old");old:close()
    U.VERSION="1.0.0-beta.13"
    Net.isOnline=function()return true end
    U.request=function(url,sink)
     local name=url:match("([^/]+)$")
     local file=assert(io.open(base.."/"..name,"rb"))
     while true do local b=file:read(16384);if not b then break end;sink(b) end;file:close();sink(nil)
    end
    row(v,"check_update").action();assert(r.settings_controller.suite_release.version=="1.0.0-beta.14")
    assert(row(v,"install_update").enabled~=false)
    pass("common update settings checks manifest and shows available version")
    row(v,"install_update").action();confirm()
    assert(lfs.attributes(paths.root.."/readerx.koplugin/old-marker"),"updated running plugin before shutdown")
    pass("download and verification completed; live module unchanged until native exit")
   end
  end,debug.traceback)
  if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1);return end
  f:close()
 end)
end
