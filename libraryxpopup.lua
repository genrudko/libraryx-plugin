-- Compact flat, icon-and-label AlReaderX-style popup; no stock ButtonDialog.
local BB=require("ffi/blitbuffer")
local Device=require("device")
local Screen=Device.screen
local UIManager=require("ui/uimanager")
local Geom=require("ui/geometry")
local Layout=require("libraryxlayout")
local Surface=require("libraryxsurface")
local Lifecycle=require("libraryxlifecycle")
local Popup=Surface:extend{kind="popup",covers_fullscreen=false,stop_events_propagation=true}
local function rect(x,y,w,h) return {x=x,y=y,w=w,h=h} end
function Popup:init()
    self.closed=false
    self.switches={};self.radios={}
    self:clearPage()
    self.g=Layout.make(Screen:getWidth(),Screen:getHeight(),"catalog","simple",nil,100,false)
    local g=self.g;local p=g.px
    local h=math.min(p(54),math.floor((g.h-p(16))/math.max(1,#self.rows)))
    local w=math.min(g.w-2*p(6),p(self.width_units or 240))
    local ph=h*#self.rows+2*p(5)
    local x=self.anchor_x and math.max(p(6),math.min(self.anchor_x-p(12),g.w-w-p(2))) or p(20)
    local y=self.anchor_y and math.max(p(6),math.min(self.anchor_y-p(32),g.h-ph-p(6))) or g.h-ph-p(6)
    if self.centered then x=math.floor((g.w-w)/2); y=g.h-ph-p(6) end
    x,y=math.floor(x),math.floor(y)
    self.panel=rect(x,y,w,ph)
    self.dimen=Geom:new{x=0,y=0,w=g.w,h=g.h}
    for i,row in ipairs(self.rows) do
        local r=rect(x+p(5),y+p(5)+(i-1)*h,w-2*p(5),h)
        if row.radio~=nil then
            local d=p(22)
            local cx=r.x+p(12);local cy=r.y+math.floor((h-d)/2)
            self.radios[#self.radios+1]={x=cx,y=cy,d=d,on=row.radio}
            self:text(row.text,rect(r.x+p(48),r.y,r.w-p(52),h),16,false,"left",BB.COLOR_BLACK,true)
        elseif row.toggle~=nil then
            local c=row.disabled and BB.COLOR_GRAY or BB.COLOR_BLACK
            self:text(row.text,rect(r.x+p(4),r.y,r.w-p(56),h),16,false,"left",c)
            local sw,sh=p(28),p(12)
            local sx,sy=r.x+r.w-p(40),r.y+math.floor((h-sh)/2)
            self.switches=self.switches or {}
            self.switches[#self.switches+1]={x=sx,y=sy,w=sw,h=sh,on=row.toggle,color=c}
        else
            if row.outline then self:icon(row.outline,rect(r.x+p(8),r.y,p(48),h),29)
            else self:text(row.icon or "",rect(r.x+p(8),r.y,p(48),h),22,false,"center") end
            self:text(row.text,rect(r.x+p(66),r.y,r.w-p(70),h),16,false,"left")
        end
        if not row.disabled then self:hit(r,function() UIManager:close(self); if row.callback then row.callback() end end) end
    end
    self:registerTouchZones({{id="libraryx_popup_tap",ges="tap",
        screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
        handler=function(ges)
            if not ges.pos then return true end
            if not Layout.hit(self.panel,ges.pos.x,ges.pos.y) then UIManager:close(self);return true end
            return self:dispatch(ges,false)
        end}})
    if Device:hasKeys() then self.key_events.Back={{"Back"}} end
end
function Popup:paintTo(bb,x,y)
    local r=self.panel
    bb:paintRoundedRect(x+r.x,y+r.y,r.w,r.h,BB.COLOR_WHITE,self.g.px(7))
    bb:paintBorder(x+r.x,y+r.y,r.w,r.h,self.g.px(1),BB.COLOR_GRAY,self.g.px(7))
    for _,l in ipairs(self.lines) do local a=l.r;bb:paintRect(x+a.x,y+a.y,a.w,a.h,l.color) end
    for _,v in ipairs(self.radios or {}) do
        bb:paintBorder(x+v.x,y+v.y,v.d,v.d,self.g.px(2),BB.COLOR_BLACK,math.floor(v.d/2))
        if v.on then local d=math.floor(v.d*.5);local m=math.floor((v.d-d)/2);bb:paintRoundedRect(x+v.x+m,y+v.y+m,d,d,BB.COLOR_BLACK,math.floor(d/2)) end
    end
    for _,v in ipairs(self.switches or {}) do
        bb:paintRoundedRect(x+v.x,y+v.y,v.w,v.h,BB.COLOR_GRAY_B,math.floor(v.h/2))
        local d=v.h+self.g.px(5)
        bb:paintRoundedRect(x+v.x+(v.on and v.w-d or 0),y+v.y-math.floor((d-v.h)/2),d,d,v.color,math.floor(d/2))
    end
    for _,v in ipairs(self.paint_items) do v.widget:paintTo(bb,x+v.x,y+v.y) end
end
function Popup:onSetDimensions() UIManager:close(self) end
function Popup.showRows(rows,x,y,opts)
    opts=opts or {}
    local popup=Popup:new{rows=rows,anchor_x=x,anchor_y=y,width_units=opts.width_units,centered=opts.centered}
    Lifecycle.track(popup)
    UIManager:show(popup)
    return popup
end
return Popup
