return function(plugin,base)
 local UI=require("ui/uimanager")
 local f=assert(io.open(base.."/restart-qa.log","w"))
 UI:scheduleIn(.7,function()
  local ok,err=xpcall(function()
   assert(plugin.active and plugin.styles and plugin.zones)
   assert(plugin.spacing.top_edge==7 and plugin.spacing.bottom_edge==11)
   assert(plugin.spacing.top_gap==0 and plugin.spacing.bottom_gap==4)
   local g=plugin:geometry()
   local m=plugin.ui.document:getPageMargins()
   assert(m.top==g.header+g.top_gap and m.bottom==g.footer+g.bottom_gap)
   assert(plugin.zones.quick_menu.rows[1][1]=="next_chapter")
   assert(not plugin.zones.enabled)
   f:write("PASS persisted four offsets and quick action layout\n")
   local menu=require("readerxtypography").menu(plugin)
   local ui=plugin.ui
   local before=ui.font.configurable.font_size
   menu[1].callback()
   local spin=UI:getTopmostVisibleWidget()
   assert(spin.value==before)
   spin.value=before+1;spin.callback(spin);UI:close(spin)
   assert(ui.font.configurable.font_size==before+1)
   menu[3].callback();spin=UI:getTopmostVisibleWidget()
   spin.value=13;spin.callback(spin);UI:close(spin)
   assert(ui.typeset.unscaled_margins[1]==13)
   f:write("PASS real typography numeric dialogs apply native settings\n")
   -- Register order and actual footer handling must work even when tap grid enabled.
   local pos={}
   for i,z in ipairs(ui._ordered_touch_zones or {}) do pos[z.def.id]=i end
   assert(pos.readerx_footer_tap and pos.crossreader_tap_map)
   local z=ui._zones.crossreader_tap_map
   plugin.zones.enabled=true
   assert(not z.handler{pos={x=10,y=g.h-1}})
   plugin.zones.enabled=false
   f:write("PASS integrated grid does not intercept panel\n")
   ui:saveSettings()
  end,debug.traceback)
  if not ok then f:write("FAIL ",err,"\n") end
  f:close();UI:quit(ok and 0 or 1)
 end)
end
