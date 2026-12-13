-- Real plugin scan action through Trapper, not only direct Scanner invocation.
return function(ui,base)
 local UI=require("ui/uimanager")
 local Trapper=require("ui/trapper")
 local time=require("ui/time")
 local log=assert(io.open(base.."/performance-ui.log","w"))
 local n=0
 local orig=Trapper.info
 Trapper.info=function(self,...)
  n=n+1
  return orig(self,...)
 end
 local start
 UI:scheduleIn(.3,function()
  start=time.now()
  ui.plugin:scanLibrary(true,base.."/Books")
 end)
 local function check()
  local elapsed=time.to_number(time.now()-start)
  local f=io.open(require("libraryxdebug").path(),"r")
  local s=f and f:read("*a") or "";if f then f:close() end
  -- In this dedicated run the debug log was cleared before start.
  if s:find("scan finish",1,true) then
   assert(not s:find("scan fatal",1,true) and not s:find("scan uncaught",1,true))
   assert(ui.repo:countBooks()==3000)
   log:write("PASS UI scan finished; elapsed=",elapsed," s; Trapper info calls=",n,"; books=3000\n")
   log:close();UI:quit(0)
  elseif elapsed>45 or s:find("scan fatal",1,true) or s:find("scan uncaught",1,true) then
   log:write("FAIL UI scan; elapsed=",elapsed,"; calls=",n,"\n",s);log:close();UI:quit(1)
  else UI:scheduleIn(.2,check) end
 end
 UI:scheduleIn(.6,check)
end
