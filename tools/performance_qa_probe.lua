return function(ui,base)
 local UI=require("ui/uimanager")
 local ffi=require("ffi")
 local time=require("ui/time")
 local S=require("libraryxsettings")
 local Repo=require("libraryrepo")
 local Index=require("indexer")
 local Meta=require("libraryxmetadata")
 local Scanner=require("scanner")
 local log=assert(io.open(base.."/perf.log","w"))
 local function out(...) for i=1,select("#",...) do log:write(tostring(select(i,...))," ") end;log:write("\n");log:flush() end
 local function now() return time.to_number(time.now()) end
 local phase={}
 local function wrap(obj,key,label)
  local orig=obj[key]
  obj[key]=function(...)
   local start=now();local a,b,c=orig(...);local p=phase[label] or {n=0,t=0};phase[label]=p;p.n=p.n+1;p.t=p.t+now()-start;return a,b,c
  end
 end
 local function dump() for k,v in pairs(phase) do out("PHASE",k,v.n,string.format("%.3f",v.t)) end;phase={} end
 local function run()
  local cold=os.getenv("LX_PERF_COLD")=="1"
  if cold then
   local count=ui.rootCounts and ui:rootCounts().books or ui:rootSummary().books
   UI:forceRePaint()
   out("COLD",count,"heap_kib",collectgarbage("count"))
   assert(count==3000)
   UI:quit(0);log:close();return
  end
  S.set("author_nickname",false);S.set("scan_aliases",false);S.set("hide_duplicates",false)
  wrap(ui.plugin.ui.bookinfo,"getDocProps","native");wrap(Meta,"read","rich");wrap(Repo,"upsertBook","write");wrap(Repo,"touchUnchanged","touch");wrap(Index,"readState","history");wrap(Index,"metadataSignature","signature")
  for _,mode in ipairs{"first","repeat"} do
   local scanner=Scanner.new(ui.plugin.ui,ui.repo)
   local t=now();local cpu=os.clock()
   local st=scanner:scanRoot(base.."/Books",{on_progress=function(s) if (s.indexed+s.unchanged)%500==0 then out("PROGRESS",mode,s.indexed,s.unchanged,now()-t) end end})
   out("SCAN",mode,"wall",now()-t,"cpu",os.clock()-cpu,"indexed",st.indexed,"unchanged",st.unchanged,"errors",st.errors,"fallback",st.metadata_fallback)
   dump();assert(st.errors==0 and st.metadata_fallback==0 and st.indexed+st.unchanged==3000)
  end
  local t=now();ui.summary=nil;ui.counts=nil
  if ui.rootCounts then local counts=ui:rootCounts();out("COUNTS",now()-t,counts.books,counts.authors,counts.series,counts.titles) end
  t=now();local summary=ui:rootSummary();out("ROOT",now()-t,summary.books)
  assert(summary.books==3000)
  t=now();local rows=ui.repo:listCatalogBooks();out("FULL",now()-t,#rows)
  local expect=require("libraryxfilters").summary(rows)
  for _,k in ipairs{"books","unknown_authors"} do assert(summary[k]==expect[k]) end
  for _,k in ipairs{"authors","series","titles","folders"} do
    for name,n in pairs(expect[k]) do assert(summary[k][name]==n,k..":"..name) end
    for name,n in pairs(summary[k]) do assert(expect[k][name]==n,k..":"..name) end
  end
  out("SUMMARY_EQUIVALENCE","PASS")
  collectgarbage("collect");out("HEAP",collectgarbage("count"))
  log:close();UI:quit(0)
 end
 UI:scheduleIn(.3,function() local ok,err=xpcall(run,debug.traceback);if not ok then out("FAIL",err);log:close();UI:quit(1) end end)
end
