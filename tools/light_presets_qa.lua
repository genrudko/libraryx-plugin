return function(r,base)
 local UI=require("ui/uimanager");local Device=require("device");local Screen=Device.screen
 local Event=require("ui/event");local Geom=require("ui/geometry");local time=require("ui/time")
 local f=assert(io.open(base.."/light-presets.log","w"));local n=0
 local function pass(x) n=n+1;f:write("PASS ",x,"\n");f:flush() end
 local function top() return UI:getTopmostVisibleWidget() end
 local function tap(b,hold)
  local d=b.dimen
  UI:sendEvent(Event:new("Gesture",{ges=hold and "hold" or "tap",pos=Geom:new{x=math.floor(d.x+d.w/2),y=math.floor(d.y+d.h/2)},time=time.now()}))
  UI:forceRePaint()
 end
 local function later(t,fn) UI:scheduleIn(t,function() local ok,err=xpcall(fn,debug.traceback);if not ok then f:write("FAIL ",err,"\n");f:close();UI:quit(1) end end) end
 later(.8,function()
  for i=1,5 do if top()==r.ui then break end;UI:close(top()) end
  if not Device:hasFrontlight() then
   Device.hasFrontlight=function() return true end
   Device.hasNaturalLight=function() return true end
   Device.hasNaturalLightApi=function() return true end
   local power=Device:getPowerDevice()
   power.fl_min=0;power.fl_max=24;power.fl_intensity=12;power.hw_intensity=12;power.is_fl_on=true
   power.fl_warmth_min=0;power.fl_warmth_max=24;power.fl_warmth=power:fromNativeWarmth(12)
   r.light_presets=require("readerxlightpresets").attach()
  end
  assert(r.light_presets,"frontlight not available")
  Device:showLightDialog();UI:forceRePaint()
  local p=top()
  assert(p.name=="FrontLightWidget" and p.rx_buttons and #p.rx_buttons==3,"extended native panel missing")
  assert(p.frame.dimen.y>=0 and p.frame.dimen.y+p.frame.dimen.h<=Screen:getHeight(),"panel clipping")
  assert(p.rx_buttons[3].dimen.y+p.rx_buttons[3].dimen.h<=Screen:getHeight())
  Screen:shot(base.."/reports/beta12-light.png")
  pass("original brightness/warmth controls and three visible preset buttons")
  p:setBrightness(22)
  if p.has_nl then p:setWarmth(2,true) end
  tap(p.rx_buttons[1],true);local d=top();assert(d~=p and d.buttons,"preset edit dialog missing")
  d.buttons[1][1].callback();UI:forceRePaint()
  assert(top()==p and p.rx_presets[1].brightness==22)
  if p.has_nl then assert(p.rx_presets[1].warmth==2) end
  pass("long press saves current native levels")
  p:setBrightness(13);if p.has_nl then p:setWarmth(15,true) end
  tap(p.rx_buttons[1]);assert(p.fl.cur==22)
  if p.has_nl then assert(p.nl.cur==2) end
  pass("tap restores both native levels")
  local M=require("readerxlightpresets")
  M.store(p,2,0,10)
  tap(p.rx_buttons[2]);assert(p.fl.cur==0)
  tap(p.rx_buttons[2]);assert(p.fl.cur==0)
  tap(p.rx_buttons[1]);assert(p.fl.cur==22)
  pass("off preset idempotent and restores nonzero light")
  tap(p.rx_buttons[3],true);d=top();d.buttons[2][1].callback();local spin=top()
  assert(spin.value_widget)
  spin.value_widget.value=17;spin.value_widget:update()
  local last=spin.layout[#spin.layout];last[#last].callback()
  assert(p.rx_presets[3].brightness==17)
  if top()~=p then UI:close(top()) end
  p:onClose();Device:showLightDialog();UI:forceRePaint();p=top()
  assert(p.rx_presets[1].brightness==22 and p.rx_presets[3].brightness==17)
  pass("numeric editor and persistence after panel reopen")
  p:onClose()
  r.light_presets:close();r.light_presets=nil
  Device:showLightDialog();assert(not top().rx_buttons);top():onClose()
  pass("unload restores original native panel")
  f:write("PASS TOTAL ",n,"\n");f:close();UI:quit(0)
 end)
end
