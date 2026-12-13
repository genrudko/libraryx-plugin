return function(ui,base)
 local UI=require("ui/uimanager");local DR=require("document/documentregistry")
 local M=require("libraryxmetadata")
 UI:scheduleIn(.3,function()
  local log=assert(io.open(base.."/archive-native.log","w"))
  for _,name in ipairs{"two.fb2.zip","readme-first.fb2.zip"} do
   local path=base.."/archive-lab/"..name
   local rich,err=M.read(path)
   log:write(name," rich=",tostring(rich and rich.title)," err=",tostring(err),"\n")
   local doc=DR:openDocument(path)
   if doc then
    local ok=doc:loadDocument(false)
    local p=ok and doc:getDocumentProps() or {}
    log:write("native loaded=",tostring(ok)," title=",tostring(p.title)," file=",tostring(doc.file),"\n")
    doc:close()
   else log:write("native could not open\n") end
  end
  log:close();UI:quit(0)
 end)
end
