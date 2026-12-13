-- Real SDL KOReader, actual FB2 covers, cold and restarted cache.
return function(ui,base)
 local UI=require("ui/uimanager")
 local S=require("libraryxsettings")
 local C=require("libraryxcovercache")
 local W=require("libraryxcoverworker")
 local t=require("ui/time")
 local BB=require("ffi/blitbuffer")
 local DocSettings=require("docsettings")
 local Index=require("indexer")
 local lfs=require("libs/libkoreader-lfs")
 local f=assert(io.open(base.."/cover-qa.log","w"))
 local n=0
 local function out(...) for j=1,select("#",...) do f:write(tostring(select(j,...))," ") end;f:write("\n");f:flush() end
 local function pass(...) n=n+1;out("PASS",...) end
 local function abort(err) out("FAIL",err);f:close();W.cancel();UI:quit(1) end
 local function guard(fn) return function() local ok,err=xpcall(fn,debug.traceback);if not ok then abort(err) end end end
 local function later(delay,fn) UI:scheduleIn(delay,guard(fn)) end
 local function wait(test,done,label)
  local start=t.now()
  local function poll()
   if test() then done(t.to_number(t.now()-start))
   elseif t.now()-start>t.s(15) then error("timeout: "..label)
   else later(.1,poll) end
  end
  later(.05,poll)
 end
 local function count(view)
  local n=0;for _,c in ipairs(view.covers) do if c.widget then n=n+1 end end
  return n
 end
 local function ready(view) return #view.covers>0 and count(view)==#view.covers end
 local function done()
  out("PASS TOTAL",n);f:close();W.cancel();UI:quit(0)
 end
 local function run()
  local restart=os.getenv("LX_COVER_RESTART")=="1"
  S.set("catalog_filters",{});S.set("hide_duplicates",false);S.set("view_mode","metadata");S.set("list_density","auto")
  ui.filters={};ui:returnToRoot();ui:setRootSearch("")
  if not restart then
   local idx=Index.new(ui.plugin.ui,ui.repo)
   for i=1,12 do assert(idx:indexFile(string.format("%s/Books/%02d.fb2",base,i),nil,os.time())) end
  end
  ui:refreshRoot();ui:showAllBooks()
  local view=ui.menus[#ui.menus]
  local top=UI:getTopmostVisibleWidget()
  if top~=view and top~=ui.plugin.library_menu and not top.kind then UI:close(top) end
  assert(view.kind=="books" and #view.covers==5 and #view.item_table==12,"kind="..tostring(view.kind).." covers="..tostring(view.covers and #view.covers).." items="..tostring(view.item_table and #view.item_table))
  if restart then
   assert(ready(view),"cache not available at first paint of new process")
   assert(C.stats().disk>=5)
   pass("restart immediate disk thumbnails",C.stats().disk)
   done();return
  end
  local initial= t.now()
  assert(not ready(view),"expected cold cache")
  pass("cold page initially nonblocking",t.to_number(t.now()-initial))
  wait(function() return ready(view) end,function(elapsed)
   pass("cold five covers background",elapsed,"workers",W.stats().workers)
   wait(function() return W.stats().workers>=2 and not W.stats().busy end,function(elapsed2)
    local updates=W.stats().updates
    local start=t.now()
    view:onGotoPage(2)
    assert(ready(view),"adjacent page was not prefetched")
    local nexttime=t.to_number(t.now()-start)
    start=t.now();view:onGotoPage(1)
    assert(ready(view),"return page was not immediately cached")
    pass("prefetch and RAM return",nexttime,t.to_number(t.now()-start),"prefetch wait",elapsed2)
    C.clearMemory()
    start=t.now();view:updateItems()
    assert(ready(view) and C.stats().disk>=5)
    pass("disk hit after RAM clear",t.to_number(t.now()-start))
    assert(W.stats().updates==updates,"cached transition triggered additional async paint")
    pass("no additional async refresh on warm pages",updates)
    -- Separate dimensions must not reuse undersized thumbnails.
    local path=view.covers[1].path
    local old=C.request(path,view.covers[1].r.w,view.covers[1].r.h)
    local different=C.request(path,old.w+10,old.h+10)
    assert(old.key~=different.key)
    view:setViewMode("tile")
    wait(function() return ready(view) end,function()
      pass("tile geometry generated separately")
      -- Rapid page changes with different generation numbers never apply
      -- a previous page's image to the new slot.
      view:onGotoPage(2);view:onGotoPage(1);view:onGotoPage(2);view:onGotoPage(1)
      assert(ready(view))
      for _,c in ipairs(view.covers) do
        assert(c.path==view.item_table[view.first+_ - 1].path)
        assert(c.widget)
      end
      pass("rapid page switches preserve current cover identities")
      view:setViewMode("metadata")
      assert(ready(view))
      W.cancel()
      -- Custom cover uses a separate identity; removal restores original.
      local before=C.request(path,old.w,old.h)
      local cover=BB.new(32,48,BB.TYPE_BB8)
      cover:paintRect(0,0,32,48,BB.COLOR_GRAY_5)
      local png=base.."/custom-cover.png";cover:writePNG(png);cover:free()
      assert(DocSettings:flushCustomCover(path,png))
      local after=C.request(path,old.w,old.h)
      assert(after.custom and after.key~=before.key)
      assert(not C.lookup(after))
      local v=assert(C.fill(after,true))
      assert(not v.empty and #v.data>0)
      os.remove(assert(DocSettings:findCustomCoverFile(path)))
      assert(C.request(path,old.w,old.h).key==before.key)
      assert(C.lookup(before))
      pass("custom cover fingerprint and restoration")
      -- Force eviction in isolated RAM cache; disk survives.
      local limit=C.RAM_LIMIT;local entries=C.RAM_COUNT
      C.RAM_LIMIT=1;C.RAM_COUNT=1;C.clearMemory()
      assert(C.lookup(before))
      assert(C.stats().bytes<=1 and C.stats().entries<=1)
      C.RAM_LIMIT=limit;C.RAM_COUNT=entries
      pass("bounded RAM cache")
      -- Source-file timestamp change must change cache identity.
      local a=lfs.attributes(path)
      assert(lfs.touch(path,a.access,a.modification+10))
      assert(C.request(path,old.w,old.h).key~=before.key)
      -- restore previous file timestamp; ctime is intentionally part of key.
      assert(lfs.touch(path,a.access,a.modification))
      pass("source change invalidates thumbnail")
      -- Make first page persistent again for restart verification.
      view:updateItems()
      wait(function() return ready(view) end,function()
       W.cancel();done()
      end,"rebuild after source change")
    end,"tile covers")
   end,"adjacent prefetch")
  end,"first page")
 end
 later(.4,run)
end
