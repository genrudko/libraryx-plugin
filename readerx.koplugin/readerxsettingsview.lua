-- E-ink settings surface. One modal, one navigation stack, no global UI patch.
local Input=require("ui/widget/container/inputcontainer")
local Geom=require("ui/geometry")
local Device=require("device")
local UI=require("ui/uimanager")
local BB=require("ffi/blitbuffer")
local Text=require("ui/widget/textwidget")
local Font=require("ui/font")
local Image=require("ui/widget/imagewidget")
local Screen=Device.screen
local View=Input:extend{name="readerx_settings",modal=false,covers_fullscreen=true,stop_events_propagation=true}
local function round(n) return math.floor(n+.5) end
function View:init()
 self.stack={}
 self.widgets={}
 self.hits={}
 if Device:hasKeys() then self.key_events.Close={{Device.input.group.Back}} end
 self:push(self.initial or "root",self.initial_args)
end
function View:frame() return self.stack[#self.stack] end
function View:freeWidgets()
 for _,w in ipairs(self.widgets) do w:free() end
 self.widgets={}
end
function View:push(route,args)
 self.stack[#self.stack+1]={route=route,args=args or {},page=1}
 self:refresh()
end
function View:popTo(depth)
 while #self.stack>depth do table.remove(self.stack) end
 if #self.stack==0 then return self:requestClose() end
 self:refresh()
end
function View:back()
 if self.preview then self:leavePreview();return true end
 if #self.stack>1 then self:popTo(#self.stack-1) else self:requestClose() end
 return true
end
function View:requestClose()
 if self.preview then self:leavePreview();return end
 self.controller:close(self)
end
function View:onClose() return self:back() end
function View:rebuild()
 if self.closed then return end
 self:freeWidgets()
 self.w,self.h=Screen:getWidth(),Screen:getHeight()
 self.unit=math.min(self.w,self.h)/600
 self.dimen=Geom:new{x=0,y=0,w=self.w,h=self.h}
 self.model=self.controller:page(self:frame(),self)
 self:prepare()
end
function View:refresh()
 if self.closed then return end
 self:rebuild()
 UI:setDirty(self,"ui",self.dimen)
end
function View:px(n) return math.max(1,round(n*self.unit)) end
function View:font(n)
 return Font:getFace("cfont",math.max(1,round(self:px(n)/Screen:scaleBySize(100)*100)))
end
function View:text(s,n,width,bold,color)
 local w=Text:new{text=tostring(s or ""),face=self:font(n),max_width=math.max(1,width),bold=bold,fgcolor=color or BB.COLOR_BLACK}
 self.widgets[#self.widgets+1]=w
 return w
end
function View:measure(s,n,bold)
 local w=Text:new{text=tostring(s or ""),face=self:font(n),bold=bold}
 local width=w:getSize().w;w:free();return width
end
function View:lines(s,n,width,maxlines,bold,color)
 local lines,line={},""
 for word in tostring(s or ""):gmatch("%S+") do
  local candidate=line=="" and word or line.." "..word
  if line~="" and self:measure(candidate,n,bold)>width then
   lines[#lines+1]=line;line=word
  else line=candidate end
 end
 if line~="" then lines[#lines+1]=line end
 if #lines>maxlines then
  local last={}
  for i=maxlines,#lines do last[#last+1]=lines[i] end
  lines[maxlines]=table.concat(last," ")
  for i=#lines,maxlines+1,-1 do lines[i]=nil end
 end
 local out,h={},0
 for _,str in ipairs(lines) do local w=self:text(str,n,width,bold,color);out[#out+1]=w;h=h+w:getSize().h end
 return out,h
end
function View:addHit(id,x,y,w,h,fn,hold)
 if fn or hold then self.hits[#self.hits+1]={id=id,x=x,y=y,w=w,h=h,fn=fn,hold=hold} end
end
function View:labelAt(w,bb,x,y,width,height,align)
 local d=w:getSize()
 local xx=x
 if align=="right" then xx=x+width-d.w elseif align=="center" then xx=x+math.floor((width-d.w)/2) end
 w:paintTo(bb,xx,y+math.max(0,math.floor((height-d.h)/2)))
end
function View:prepare()
 local px=function(n) return self:px(n) end
 self.hits={};self.pages={}
 self.margin=px(16);self.header=px(58);self.footer=px(44)
 local bodyw=self.w-2*self.margin
 local maxh=self.h-self.header-self.footer
 local page,y={},0
 local function flush() if #page>0 then self.pages[#self.pages+1]=page;page={};y=0 end end
 for _,row in ipairs(self.model.rows or {}) do
  local l={row=row}
  if row.kind=="section" then
   l.h=px(31);l.label=self:text(row.label,15,bodyw,true)
  elseif row.kind=="help" then
   l.inset=0;l.rhs=0
   l.label,l.lh=self:lines(row.label,21,bodyw-px(8),2,true)
   local maxlines=math.max(2,math.floor((maxh-l.lh-px(26))/self:px(20)))
   l.desc,l.dh=self:lines(row.desc,17,bodyw-px(8),maxlines,false)
   l.h=l.lh+l.dh+px(26)
  elseif row.kind=="zonegrid" then
   local h=math.min(px(320),round(maxh*.53),maxh-px(8))
   local w=math.min(bodyw,round(h*self.w/self.h))
   l.h=h+px(8);l.grid={w=w,h=h}
   l.cells={}
   local g=self.controller.owner.active and self.controller.owner:geometry()
   if g then l.footerY=round(h*(g.h-g.footer)/g.h);l.footerH=math.max(1,round(h*g.footer_content/g.h)) end
   local xs,ys=row.zones.boundaries(w,h,row.sizes)
   for i=1,9 do
    local rr,cc=math.floor((i-1)/3)+1,(i-1)%3+1
    local x1,x2=round(xs[cc]),round(xs[cc+1])
    local y1,y2=round(ys[rr]),round(ys[rr+1])
    local cw,ch=x2-x1,y2-y1
    local label=self:text(tostring(i).." "..row.short(i),17,math.max(1,cw-px(4)),true)
    l.cells[#l.cells+1]={i=i,x=x1,y=y1,w=cw,h=ch,label=label}
   end
  elseif row.kind=="quickgrid" then
   local maxrows=#row.model.rows(row.config,true)
   local cols=1
   for _,r in ipairs(row.config.rows) do cols=math.max(cols,#r) end
   local cfg=row.model.normalize(row.config)
   local w=bodyw;local h=math.min(px(260),maxh-px(8))
   local scale=math.min(w/600,h/(maxrows*cfg.size+12))
   local cell=math.min(round(cfg.size*scale),math.floor((w-px(12))/cols),math.floor((h-px(12))/maxrows))
   cell=math.max(1,cell)
   l.h=maxrows*cell+px(14);l.grid={w=cols*cell,h=maxrows*cell}
   l.cells={}
   for ri,r in ipairs(cfg.rows) do
    local offset=cfg.align=="right" and (cols-#r)*cell or cfg.align=="center" and round((cols-#r)*cell/2) or 0
    for ci,a in ipairs(r) do
     local sz=math.max(1,round(cell*cfg.icon/100))
     local icon
     if a~="none" then
      local ok,obj=pcall(Image.new,Image,{file=row.path.."/icons/"..a..".svg",width=sz,height=sz,alpha=true,is_icon=true})
      if ok then icon=obj;self.widgets[#self.widgets+1]=obj end
     end
     local empty=a=="none" and self:text("+",20,cell,false,BB.COLOR_GRAY_5) or nil
     l.cells[#l.cells+1]={r=ri,c=ci,x=offset+(ci-1)*cell,y=(ri-1)*cell,w=cell,h=cell,icon=icon,sz=sz,a=a,empty=empty}
    end
   end
  else
   local val=row.value
   local icon=row.toggle~=nil or row.arrow or val~=nil
   local rhs=icon and px(24) or 0
   if val~=nil then rhs=rhs+math.min(round(bodyw*.40),self:measure(tostring(val),19,false)+px(12)) end
   local inset=0
   if row.icon then
    local sz=px(28)
    local path=self.controller.owner.path.."/zones/icons/"..row.icon..".svg"
    local ok,obj=pcall(Image.new,Image,{file=path,width=sz,height=sz,alpha=true,is_icon=true})
    if ok then l.icon=obj;l.iconSize=sz;self.widgets[#self.widgets+1]=obj;inset=px(42) end
   end
   l.inset=inset
   local left=bodyw-rhs-px(8)-inset
   local color=row.enabled==false and BB.COLOR_GRAY_5 or BB.COLOR_BLACK
   l.label,l.lh=self:lines(row.label,21,left,2,row.icon~=nil,color)
   if row.desc then l.desc,l.dh=self:lines(row.desc,16,math.max(px(40),left),2,false,color) else l.dh=0 end
   l.h=math.max(px(row.icon and 77 or 55),l.lh+l.dh+px(18))
   if val~=nil then l.value=self:text(tostring(val),19,math.max(px(20),rhs-px(25)),false,color) end
   if row.arrow then l.arrow=self:text("›",27,px(24),false) end
   l.rhs=rhs
  end
  l.h=math.min(l.h,maxh)
  if y+l.h>maxh and #page>0 then flush() end
  l.y=y;page[#page+1]=l;y=y+l.h
 end
 flush();if #self.pages==0 then self.pages={{}} end
 local f=self:frame();f.page=math.max(1,math.min(f.page or 1,#self.pages))
 if f.anchor then
  for i,page in ipairs(self.pages) do
   for _,l in ipairs(page) do if l.row.id==f.anchor then f.page=i end end
  end
 end
 self.title=self:text(self.model.title,23,self.w-px(166),true)
 self.helpText=self:text("?",26,px(44),true)
 self.backText=self:text("‹",32,px(44),true)
 self.closeText=self:text("×",29,px(44),true)
 self.prevText=self:text("‹",27,px(42),true)
 self.nextText=self:text("›",27,px(42),true)
 self.pageText=self:text(tostring(f.page).." / "..tostring(#self.pages),17,px(125),false)
 self.returnText=self:text(self.controller:t("Вернуться к настройкам","Return to settings"),20,self.w-px(30),true)
end
function View:paintTo(bb,ox,oy)
 ox,oy=ox or 0,oy or 0
 if self.w~=Screen:getWidth() or self.h~=Screen:getHeight() then self:rebuild() end
 local px=function(n) return self:px(n) end
 if self.refresh_on_expose and not self.preview and UI:getTopmostVisibleWidget()==self then
  self.refresh_on_expose=false
  self:rebuild()
 end
 self.hits={}
 if self.preview then
  local y=self.h-px(52)
  bb:paintRect(ox,oy+y,self.w,px(52),BB.COLOR_WHITE)
  bb:paintRect(ox,oy+y,self.w,px(1),BB.COLOR_BLACK)
  self:labelAt(self.returnText,bb,ox,oy+y,self.w,px(52),"center")
  self:addHit("preview_back",0,0,self.w,self.h,function() self:leavePreview() end)
  return
 end
 bb:paintRect(ox,oy,self.w,self.h,BB.COLOR_WHITE)
 self:labelAt(self.backText,bb,ox,oy,px(52),self.header,"center")
 self:labelAt(self.closeText,bb,ox+self.w-px(52),oy,px(52),self.header,"center")
 self:labelAt(self.helpText,bb,ox+self.w-px(104),oy,px(50),self.header,"center")
 self:labelAt(self.title,bb,ox+px(54),oy,self.w-px(162),self.header,"center")
 bb:paintRect(ox,oy+self.header-px(1),self.w,px(1),BB.COLOR_BLACK)
 self:addHit("back",0,0,px(54),self.header,function() self:back() end)
 self:addHit("close",self.w-px(54),0,px(54),self.header,function() self:requestClose() end)
 self:addHit("help",self.w-px(104),0,px(50),self.header,function() self.controller:openHelp(self) end)
 local x,w=self.margin,self.w-2*self.margin
 local f=self:frame()
 for _,l in ipairs(self.pages[f.page]) do
  local r,y=l.row,self.header+l.y
  if r.kind=="section" then
   bb:paintRect(ox,oy+y,self.w,l.h,BB.COLOR_GRAY_E)
   self:labelAt(l.label,bb,ox+x,oy+y,w,l.h)
  elseif r.kind=="zonegrid" or r.kind=="quickgrid" then
   local gx=x+math.floor((w-l.grid.w)/2)
   local gy=y+px(4)
   for _,c in ipairs(l.cells) do
    local xx,yy=gx+c.x,gy+c.y
    if r.kind=="zonegrid" then
     bb:paintBorder(ox+xx,oy+yy,c.w,c.h,px(1),BB.COLOR_BLACK)
     if c.label:getSize().h<=c.h then self:labelAt(c.label,bb,ox+xx,oy+yy,c.w,c.h,"center") end
     self:addHit("zone:"..c.i,xx,yy,c.w,c.h,function() r.choose(c.i) end,function() self.controller:info(r.name(c.i)) end)
    else
     bb:paintBorder(ox+xx,oy+yy,c.w,c.h,px(1),BB.COLOR_BLACK)
     if c.icon then c.icon:paintTo(bb,ox+xx+round((c.w-c.sz)/2),oy+yy+round((c.h-c.sz)/2))
     elseif c.empty then self:labelAt(c.empty,bb,ox+xx,oy+yy,c.w,c.h,"center") end
     self:addHit("quick:"..c.r..":"..c.c,xx,yy,c.w,c.h,function() r.choose(c.r,c.c) end,function() self.controller:info(r.name(c.a)) end)
    end
   end
   if r.kind=="zonegrid" and l.footerY and l.footerH then
    bb:paintRect(ox+gx+px(1),oy+gy+l.footerY,math.max(1,l.grid.w-2*px(1)),l.footerH,BB.COLOR_GRAY_9)
   end
  else
   local yy=y+math.floor((l.h-l.lh-l.dh)/2)
   if l.icon then l.icon:paintTo(bb,ox+x,oy+y+math.floor((l.h-l.iconSize)/2)) end
   for _,tw in ipairs(l.label) do tw:paintTo(bb,ox+x+l.inset,oy+yy);yy=yy+tw:getSize().h end
   for _,tw in ipairs(l.desc or {}) do tw:paintTo(bb,ox+x+l.inset,oy+yy);yy=yy+tw:getSize().h end
   local rx=self.w-x
   if r.toggle~=nil then
    local s=px(22);local xx=rx-s;local yy2=y+math.floor((l.h-s)/2)
    bb:paintBorder(ox+xx,oy+yy2,s,s,px(1),BB.COLOR_BLACK)
    if r.toggle then bb:paintRect(ox+xx+px(5),oy+yy2+px(5),s-px(10),s-px(10),BB.COLOR_BLACK) end
   elseif r.arrow then
    self:labelAt(l.arrow,bb,ox+rx-px(24),oy+y,px(24),l.h,"center")
   end
   if l.value then self:labelAt(l.value,bb,ox+rx-l.rhs,oy+y,l.rhs-px(25),l.h,"right") end
   bb:paintRect(ox+x,oy+y+l.h-px(1),w,px(1),BB.COLOR_GRAY_C or BB.COLOR_GRAY_9)
   self:addHit(r.id,x,y,w,l.h,r.enabled~=false and r.action or nil,function()
    self.controller:rowHelp(r)
   end)
  end
 end
 if #self.pages==1 then return end
 local fy=self.h-self.footer
 bb:paintRect(ox,oy+fy,self.w,px(1),BB.COLOR_BLACK)
 if f.page>1 then
  self:labelAt(self.prevText,bb,ox,oy+fy,px(76),self.footer,"center")
  self:addHit("prev",0,fy,px(76),self.footer,function() self:turn(-1) end)
 end
 if f.page<#self.pages then
  self:labelAt(self.nextText,bb,ox+self.w-px(76),oy+fy,px(76),self.footer,"center")
  self:addHit("next",self.w-px(76),fy,px(76),self.footer,function() self:turn(1) end)
 end
 self:labelAt(self.pageText,bb,ox,oy+fy,self.w,self.footer,"center")
end
function View:turn(delta)
 local f=self:frame()
 local n=math.max(1,math.min(#self.pages,f.page+delta))
 if n~=f.page then f.page=n;f.anchor=nil;self:refresh() end
end
function View:onKeyPress(key)
 Input.onKeyPress(self,key)
 return true
end
function View:onKeyRepeat(key) return true end
function View:onGesture(ges)
 if not ges then return true end
 if ges.ges=="swipe" and not self.preview then
  local d=ges.direction
  if d=="west" or d=="north" then self:turn(1) elseif d=="east" or d=="south" then self:turn(-1) end
 elseif ges.ges=="tap" or ges.ges=="hold" then
  local p=ges.pos
  if p then for _,a in ipairs(self.hits) do
   if p.x>=a.x and p.x<a.x+a.w and p.y>=a.y and p.y<a.y+a.h then
    local fn
    if ges.ges=="tap" then fn=a.fn else fn=a.hold end
    if fn then
     if ges.ges=="tap" and a.id~="back" and a.id~="close" and a.id~="prev" and a.id~="next" and a.id~="preview_back" and a.id~="help" then self:frame().anchor=a.id end
     fn()
     if not self.closed and UI:getTopmostVisibleWidget()~=self then self.refresh_on_expose=true end
    end
    break
   end
  end end
 end
 return true
end
function View:enterPreview()
 self.preview=true;self.covers_fullscreen=false
 UI:setDirty("all","ui")
end
function View:leavePreview()
 self.preview=false;self.covers_fullscreen=true;self:refresh()
end
function View:onSetDimensions() self:refresh();return true end
function View:onShow() UI:setDirty(self,"ui",self.dimen) end
function View:onCloseWidget()
 self.closed=true;self:freeWidgets()
 if self.controller.view==self then self.controller.view=nil end
 UI:setDirty(nil,"ui",self.dimen)
end
return View
