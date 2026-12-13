-- Compact non-dimming, coordinate-anchored modal. Only the panel is painted.
local InputContainer=require("ui/widget/container/inputcontainer")
local Geom=require("ui/geometry")
local Device=require("device")
local UI=require("ui/uimanager")
local BB=require("ffi/blitbuffer")
local Image=require("ui/widget/imagewidget")
local Panel=InputContainer:extend{modal=true,name="readerx_quick_panel",stop_events_propagation=true}
function Panel:init()
 self.layout=self.model.geometry(Device.screen:getWidth(),Device.screen:getHeight(),self.model.rows(self.config,self.editing),self.anchor,self.config)
 local g=self.layout
 self.dimen=Geom:new{x=g.x,y=g.y,w=g.w,h=g.h}
 self.icons={}
 for i,c in ipairs(g.cells) do
  c.enabled=self.editing or self.available(c.action)
  if c.action~="none" or self.editing then self.icons[i]=Image:new{file=self.path.."/icons/"..c.action..(c.enabled and "" or "-disabled")..".svg",
   width=g.icon,height=g.icon,alpha=true,is_icon=true} end
 end
 if Device:hasKeys() then self.key_events.Close={ { Device.input.group.Back } } end
end
function Panel:paintTo(bb,x,y)
 local g=self.layout
 bb:paintRoundedRect(x+g.x,y+g.y,g.w,g.h,BB.COLOR_WHITE,g.radius)
 bb:paintBorder(x+g.x,y+g.y,g.w,g.h,g.border,BB.COLOR_GRAY_5,g.radius)
 for i,c in ipairs(g.cells) do
  if self.editing then bb:paintBorder(x+c.x,y+c.y,c.w,c.h,g.border,BB.COLOR_GRAY_9) end
  if self.icons[i] then self.icons[i]:paintTo(bb,x+c.x+math.floor((c.w-g.icon)/2),y+c.y+math.floor((c.h-g.icon)/2)) end
 end
end
function Panel:onShow() UI:setDirty(self,"ui",self.dimen) end
function Panel:onCloseWidget()
 for _,v in ipairs(self.icons) do v:free() end;self.icons={}
 UI:setDirty(nil,"ui",self.dimen)
end
function Panel:onClose() UI:close(self);if self.editing then self.edit_close() end;return true end
function Panel:onSetDimensions() UI:close(self);return true end
function Panel:onSuspend() UI:close(self);return true end
function Panel:cellAt(pos)
 if not pos then return end
 for _,c in ipairs(self.layout.cells) do
  if pos.x>=c.x and pos.x<c.x+c.w and pos.y>=c.y and pos.y<c.y+c.h then return c end
 end
end
function Panel:onGesture(ges)
 if not ges then return true end
 if ges.ges=="tap" then
  local c=self:cellAt(ges.pos)
  if self.editing and c then
   UI:close(self);self.edit(c.row,c.col);return true
  end
  if c and not c.enabled then return true end
  local a=c and c.action
  if not c and ges.pos and ges.pos.x>=self.dimen.x and ges.pos.x<self.dimen.x+self.dimen.w and ges.pos.y>=self.dimen.y and ges.pos.y<self.dimen.y+self.dimen.h then return true end
  self:onClose()
  if a then self.dispatch(a) end
 elseif ges.ges=="hold" then
  local c=self:cellAt(ges.pos)
  if c then UI:show(require("ui/widget/infomessage"):new{text=self.label(c.action),timeout=2}) end
 end
 return true
end
return Panel
