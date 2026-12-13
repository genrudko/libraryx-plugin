return function(ui,base)
 local UI=require("ui/uimanager")
 local Repo=require("libraryrepo")
 local Storage=require("storage")
 local Model=require("model")
 local F=require("libraryxfilters")
 local Scanner=require("scanner")
 local fs=require("libs/libkoreader-lfs")
 local log=assert(io.open(base.."/performance-safety.log","w"))
 local function pass(id,msg) log:write("PASS ",id," ",msg,"\n");log:flush() end
 local function run()
  local dir=base.."/safety-books"
  fs.mkdir(dir)
  local source=base.."/Books/00/book-0000.fb2.zip"
  local f=assert(io.open(source,"rb"));local content=f:read("*a");f:close()
  for i=1,80 do local f=assert(io.open(string.format("%s/%03d.fb2.zip",dir,i),"wb"));f:write(content);f:close() end
  local dbpath=base.."/safety.sqlite3"
  os.remove(dbpath);os.remove(dbpath.."-wal");os.remove(dbpath.."-shm")
  local repo=Repo.new(Storage.new(dbpath))
  local scanner=Scanner.new(ui.plugin.ui,repo)
  local st=scanner:scanRoot(dir,{})
  assert(st.indexed==80 and st.errors==0 and repo:countBooks()==80)
  local before=repo:listCatalogBooks()
  repo:setFavorite(before[1].id,"to_read",true)
  repo:updateReadingState(before[1].path,1234567,.42,"reading")
  local selected_path=before[1].path
  local id=before[1].id
  -- Cancel after 70 processed; 64 are checkpointed, the last partial batch
  -- is committed, and the 10 unseen records remain active.
  local called=0
  local stopped=scanner:scanRoot(dir,{force_reindex=true,
      on_progress=function(s) called=s.indexed+s.unchanged end,
      should_cancel=function() return called>=70 end})
  assert(stopped.cancelled and stopped.indexed==70 and repo:countBooks()==80 and not repo.scan_batch)
  local book=repo:getBookDetails(id)
  assert(book.id==id and book.last_read_at==1234567 and book.percent_finished==.42 and repo:hasFavorite(id,"to_read"))
  pass("P01","cancel after 70, checkpoint and partial commit, no deactivation or data loss")
  -- Inject failure after the books and metadata rows have been written.
  local broken=Model.bookRecord(selected_path,fs.attributes(selected_path),{title="CORRUPT",authors="Wrong"}, {},os.time())
  broken.series_list={{name=nil,path="broken"}}
  repo:beginScanBatch()
  local ok=pcall(repo.upsertBook,repo,broken)
  assert(not ok)
  local next=Model.bookRecord(dir.."/test.fb2",{size=1,modification=1},{title="Valid",authors="Another"}, {},os.time())
  repo:upsertBook(next)
  repo:endScanBatch(true)
  local restored=repo:getBookDetails(id)
  assert(restored.title==book.title and restored.authors==book.authors and restored.series==book.series and restored.percent_finished==.42 and repo:hasFavorite(id,"to_read"))
  assert(repo:countBooks()==81)
  pass("P02","SQL constraint failure rolls back only failed book; subsequent row commits")
  -- Simulate fatal callback while a partially processed batch is pending.
  local fail=pcall(scanner.scanRoot,scanner,dir,{force_reindex=true,on_progress=function(s) if s.indexed==3 then error("injected fatal") end end})
  assert(not fail and not repo.scan_batch and repo:countBooks()==81)
  pass("P03","fatal traversal callback releases writer and rolls back pending batch")
  local sum=repo:catalogSummary()
  local exp=F.summary(repo:listCatalogBooks())
  local counts=repo:catalogCounts()
  assert(counts.books==sum.books and counts.authors==F.countKeys(sum.authors)+(sum.unknown_authors>0 and 1 or 0) and counts.series==F.countKeys(sum.series) and counts.titles==F.countKeys(sum.titles))
  for _,k in ipairs{"books","unknown_authors"} do assert(sum[k]==exp[k]) end
  for _,k in ipairs{"authors","series","titles","folders"} do for name,n in pairs(exp[k]) do assert(sum[k][name]==n) end;for name,n in pairs(sum[k]) do assert(exp[k][name]==n) end end
  pass("P04","SQL root aggregates identical to full catalog on mixed legacy/new/duplicate rows")
  assert(repo.storage:open():rowexec("PRAGMA integrity_check;")=="ok")
  assert(not repo.storage:open():prepare("PRAGMA foreign_key_check;"):step())
  repo.storage:close()
  pass("P05","SQLite integrity and foreign-key checks")
  -- Complete standalone book must avoid native open, no annotation uses fallback.
  local I=require("indexer")
  local direct=I.new(ui.plugin.ui,Repo.new(Storage.new(base.."/optional.sqlite3")))
  local calls=0
  local native=ui.plugin.ui.bookinfo.getDocProps
  ui.plugin.ui.bookinfo.getDocProps=function(self,path,props,no_open) if not no_open then calls=calls+1 end;return native(self,path,props,no_open) end
  local optional=base.."/optional-lab/"
  local ok,b=direct:indexFile(optional.."standalone.fb2.zip",1,os.time())
  assert(ok and b.title=="standalone" and not b.series and calls==0)
  local ok,n=direct:indexFile(optional.."no_annotation.fb2.zip",1,os.time())
  assert(ok and n.description and n.description:find("Document:",1,true) and calls==1)
  direct.repo.storage:close()
  ui.plugin.ui.bookinfo.getDocProps=native
  pass("P06","standalone rich book fast path, native fallback retains missing annotation metadata")
 end
 UI:scheduleIn(.3,function()
  local ok,err=xpcall(run,debug.traceback)
  if not ok then log:write("FAIL ",tostring(err),"\n") else log:write("PASS TOTAL 6\n") end
  log:close();UI:quit(ok and 0 or 1)
 end)
end
