return function(ui,base)
 local UI=require("ui/uimanager")
 local I=require("indexer")
 local Repo=require("libraryrepo")
 local Storage=require("storage")
 local M=require("libraryxmetadata")
 local Registry=require("document/documentregistry")
 local DocSettings=require("docsettings")
 local log=assert(io.open(base.."/genre-qa.log","w"))
 local function out(...) for j=1,select("#",...) do log:write(tostring(select(j,...))," ") end;log:write("\n");log:flush() end
 local function run()
  local db=base.."/genre.sqlite3"
  os.remove(db);os.remove(db.."-wal");os.remove(db.."-shm")
  local repo=Repo.new(Storage.new(db))
  local index=I.new(ui.plugin.ui,repo)
  local calls=0
  local orig=Registry.openDocument
  Registry.openDocument=function(...) calls=calls+1;return orig(...) end
  local names={"no_genre","blank_genre","keyword","keyword_date","date_attr","date_text","date_both","source_genre","unknown_genre","no_genre_no_series"}
  for _,n in ipairs(names) do
   local path=base.."/genre-lab/"..n..".fb2.zip"
   local before=calls
   local ok,b=index:indexFile(path,1,os.time())
   assert(ok and b.title==n and calls==before,"unexpected native document open: "..n)
   assert(b.description=="Описание.")
   local got=table.concat(b.genres,"\n")
   local expected=({keyword_date="2009",date_text="21 мая 2011",date_both="Весна 2018",unknown_genre="sf_unknown"})[n] or ""
   assert(got==expected,n..": "..got.." ~= "..expected)
   if n=="date_attr" or n=="keyword_date" then assert(b.rich.date=="2009-01-02") end
   if n=="no_genre_no_series" then assert(not b.series) end
   out("PASS",n,"keywords",string.format("%q",got))
  end
  assert(calls==0)
  -- Explicit correction on a genre-less FB2 must win.
  local path=base.."/genre-lab/no_genre.fb2.zip"
  local ds=DocSettings.openSettingsFile()
  ds:saveSetting("custom_props",{title="Custom title",keywords="custom genre"})
  ds:saveSetting("doc_props",{title="no_genre",authors="Иван Петров"})
  assert(ds:flushCustomMetadata(path))
  local ok,b=index:indexFile(path,2,os.time());assert(ok and b.title=="Custom title" and b.genres[1]=="custom genre" and calls==0)
  os.remove(assert(DocSettings:findCustomMetadataFile(path)))
  ok,b=index:indexFile(path,3,os.time());assert(ok and b.title=="no_genre" and #b.genres==0 and calls==0)
  out("PASS custom genre and reset")
  local no_annotation=base.."/optional-lab/no_annotation.fb2.zip"
  ok,b=index:indexFile(no_annotation,4,os.time());assert(ok and b.description and b.description:find("Document:",1,true) and calls==1)
  out("PASS no annotation retains native fallback")
  Registry.openDocument=orig
  assert(repo.storage:open():rowexec("PRAGMA integrity_check;")=="ok")
  assert(not repo.storage:open():prepare("PRAGMA foreign_key_check;"):step())
  repo.storage:close()
  out("PASS TOTAL 12")
 end
 UI:scheduleIn(.3,function()
  local ok,err=xpcall(run,debug.traceback)
  if not ok then out("FAIL",err) end
  log:close();UI:quit(ok and 0 or 1)
 end)
end
