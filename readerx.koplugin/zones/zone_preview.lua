-- Diagram uses the same boundary math as the live touch dispatcher.
local Input=require("ui/widget/container/inputcontainer")
local Geom=require("ui/geometry")
local Device=require("device")
local UI=require("ui/uimanager")
local BB=require("ffi/blitbuffer")
local Text=require("ui/widget/textwidget")
local Font=require("ui/font")
local Screen=Device.screen
local Preview=Input:extend{modal=true,name="readerx_zone_preview",stop_events_propagation=true}
function Preview:init()
    self.sw,self.sh=Screen:getWidth(),Screen:getHeight()
    local function px(n) return math.max(1,math.floor(n*math.min(self.sw,self.sh)/600+.5)) end
    self.px=px
    local margin=px(16)
    local head,foot=px(42),px(46)
    local scale=math.min((self.sw-4*margin)/self.sw,(self.sh-4*margin-head-foot)/self.sh)
    local w,h=math.floor(self.sw*scale),math.floor(self.sh*scale)
    self.dimen=Geom:new{x=math.floor((self.sw-w-2*margin)/2),y=math.floor((self.sh-h-head-foot)/2),w=w+2*margin,h=h+head+foot}
    self.map=Geom:new{x=self.dimen.x+margin,y=self.dimen.y+head,w=w,h=h}
    self.xs,self.ys=self.model.boundaries(w,h,self.sizes)
    self.header_h=math.min(h,math.floor(self.header*h/self.sh+.5))
    self.footer_h=math.min(h-self.header_h,math.floor(self.footer*h/self.sh+.5))
    self.texts={}
    self.labels={}
    local function add(text,x,y,w,h,size,bold)
        if w<px(6) or h<px(8) then return end
        local face=Font:getFace("cfont",size)
        local item=Text:new{text=text,face=face,bold=bold,max_width=w}
        local d=item:getSize()
        if d.h<=h then
            self.texts[#self.texts+1]=item
            self.labels[#self.labels+1]={item=item,x=x+math.floor((w-d.w)/2),y=y+math.floor((h-d.h)/2)}
        else item:free() end
    end
    add(self.title,self.dimen.x+margin,self.dimen.y,w,head,19,true)
    add(self.hint,self.dimen.x+margin,self.map.y+h,w,foot,14,false)
    for r=1,3 do for c=1,3 do
        local x1,x2=math.floor(self.xs[c]+.5),math.floor(self.xs[c+1]+.5)
        local y1=math.max(self.header_h,math.floor(self.ys[r]+.5))
        local y2=math.min(h-self.footer_h,math.floor(self.ys[r+1]+.5))
        local i=(r-1)*3+c
        if y2>y1 then
            add(i.." "..self.label(i),self.map.x+x1+px(2),self.map.y+y1,x2-x1-px(4),y2-y1,17,true)
        end
    end end
    if self.header_h>0 then add(self.blocked,self.map.x,self.map.y,w,self.header_h,12,false) end
    if self.footer_h>0 then add(self.blocked,self.map.x,self.map.y+h-self.footer_h,w,self.footer_h,12,false) end
    if Device:hasKeys() then self.key_events.Close={{Device.input.group.Back}} end
end
function Preview:paintTo(bb,x,y)
    local d,m=self.dimen,self.map
    local border=self.px(1)
    bb:paintRoundedRect(x+d.x,y+d.y,d.w,d.h,BB.COLOR_WHITE,self.px(5))
    bb:paintBorder(x+d.x,y+d.y,d.w,d.h,border,BB.COLOR_BLACK,self.px(5))
    for r=1,3 do for c=1,3 do
        local x1,x2=math.floor(self.xs[c]+.5),math.floor(self.xs[c+1]+.5)
        local y1,y2=math.floor(self.ys[r]+.5),math.floor(self.ys[r+1]+.5)
        bb:paintRect(x+m.x+x1,y+m.y+y1,x2-x1,y2-y1,(r+c)%2==0 and BB.COLOR_WHITE or BB.COLOR_GRAY_E)
    end end
    for i=2,3 do
        bb:paintRect(x+m.x+math.floor(self.xs[i]+.5),y+m.y,border,m.h,BB.COLOR_BLACK)
        bb:paintRect(x+m.x,y+m.y+math.floor(self.ys[i]+.5),m.w,border,BB.COLOR_BLACK)
    end
    if self.header_h>0 then bb:paintRect(x+m.x,y+m.y,m.w,self.header_h,BB.COLOR_GRAY_9) end
    if self.footer_h>0 then bb:paintRect(x+m.x,y+m.y+m.h-self.footer_h,m.w,self.footer_h,BB.COLOR_GRAY_9) end
    bb:paintBorder(x+m.x,y+m.y,m.w,m.h,border,BB.COLOR_BLACK)
    for _,v in ipairs(self.labels) do v.item:paintTo(bb,x+v.x,y+v.y) end
end
function Preview:onShow() UI:setDirty(self,"ui",self.dimen) end
function Preview:onCloseWidget()
    for _,w in ipairs(self.texts) do w:free() end
    self.texts={}
    UI:setDirty(nil,"ui",self.dimen)
end
function Preview:onClose() UI:close(self);self.back();return true end
function Preview:onSetDimensions() UI:close(self);return true end
function Preview:onSuspend() UI:close(self);return true end
function Preview:onGesture(ges)
    if ges and ges.ges=="tap" and ges.pos then
        local x,y=ges.pos.x-self.map.x,ges.pos.y-self.map.y
        if x>=0 and x<self.map.w and y>=0 and y<self.map.h then
            if y>=self.header_h and y<self.map.h-self.footer_h then
                local z=self.model.zone(x,y,self.map.w,self.map.h,self.sizes)
                if z then UI:close(self);self.choose(z) end
            end
        else self:onClose() end
    end
    return true
end
return Preview
