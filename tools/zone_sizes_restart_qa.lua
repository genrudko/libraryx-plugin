return function(plugin,base)
 local UI=require("ui/uimanager");local f=assert(io.open(base.."/zone-sizes-restart.log","w"))
 UI:scheduleIn(.8,function()
  local ok,err=xpcall(function()
   local z=plugin.zones;local s=z.sizes
   assert(s.left==27 and s.right==45 and s.top==18 and s.bottom==25)
   assert(z.profile.short[5]==2)
   assert(not z.enabled)
   f:write("PASS all four resized edges, action assignment and opt-in state survive process restart\n")
  end,debug.traceback)
  if not ok then f:write("FAIL ",err,"\n") end
  f:close();UI:quit(ok and 0 or 1)
 end)
end
