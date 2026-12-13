return function(r,base)
 local UI=require("ui/uimanager")
 local f=assert(io.open(base.."/chapter-break.log","w"))
 UI:scheduleIn(1,function()
  local ok,err=xpcall(function()
   local s=r.styles;local doc=r.ui.document
   local p=s.styles.copy(s.styles.DEFAULT)
   local paths={
    "/FictionBook/body/section/title/p/text().0",
    "/FictionBook/body/section/section[1]/title/p/text().0",
    "/FictionBook/body/section/section[1]/section[1]/title/p/text().0",
    "/FictionBook/body/section/section[1]/section[2]/title/p/text().0",
    "/FictionBook/body/section/section[2]/title/p/text().0"}
   local function pages()
    local a={}
    for i,x in ipairs(paths) do assert(doc:isXPointerInDocument(x),x);a[i]=doc:getPageFromXPointer(x) end
    f:write(table.concat(a,","),"\n");f:flush();return a
   end
   assert(s:_set_live(p));local old=pages()
   assert(old[1]<old[2] and old[2]<old[3],"fixture not reproducing nested breaks")
   p=assert(s.styles.set(p,"heading","page_start","grouped"))
   assert(s:_set_live(p));local a=pages()
   assert(a[1]==a[2] and a[2]==a[3],"grouped headings on separate pages")
   assert(a[4]>a[3] and a[5]>a[4],"subsequent section break lost")
   r.ui:handleEvent(require("ui/event"):new("GotoXPointer",paths[1]))
   UI:forceRePaint();require("device").screen:shot(base.."/reports/beta14-grouped.png")
   f:write("PASS nested volume/part/chapter on same page, following chapters and parts start new pages\n")
   assert(s:_set_live(assert(s.styles.set(p,"heading","page_start","always"))));local b=pages()
   assert(b[1]<b[2] and b[2]<b[3])
   f:write("PASS existing forced policy retained\n")
  end,debug.traceback)
  if not ok then f:write("FAIL ",err,"\n") end;f:close();UI:quit(ok and 0 or 1)
 end)
end
