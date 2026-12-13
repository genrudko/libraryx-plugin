return function(plugin,base)
 local UI=require("ui/uimanager");local f=assert(io.open(base.."/quick-custom-restart.log","w"))
 UI:scheduleIn(.8,function()
  local ok,err=xpcall(function()
   local cfg=plugin.zones.quick_menu
   assert(cfg.version==3 and #cfg.rows==4 and #cfg.rows[1]==6 and #cfg.rows[2]==3 and #cfg.rows[3]==5)
   assert(cfg.rows[2][2]=="library" and cfg.rows[2][3]=="font_bigger")
   assert(cfg.size==74 and cfg.icon==54 and cfg.align=="right" and cfg.anchor=="bottom" and cfg.keep_empty)
   f:write("PASS all custom row shapes, action order, sizes and placement survive a fresh reader process\n")
  end,debug.traceback)
  if not ok then f:write("FAIL ",err,"\n") end
  f:close();UI:quit(ok and 0 or 1)
 end)
end
