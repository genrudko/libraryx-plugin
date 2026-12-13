-- Secondary lists reuse the independent LibraryX E-Ink shell, not TouchMenu.
local Surface=require("libraryxsurface")
local UIManager=require("ui/uimanager")
local Lifecycle=require("libraryxlifecycle")
local BB=require("ffi/blitbuffer")
local Choice=Surface:extend{kind="choice",enable_search=false,show_more=false}
local function rect(x,y,w,h) return {x=x,y=y,w=w,h=h} end
function Choice:catalogRow(item,r)
    local p=self.g.px
    local left=r.x+p(10)
    if item.outline then
        self:icon(item.outline,rect(left,r.y,p(48),r.h),27)
        left=left+p(56)
    end
    local right=r.x+r.w-p(8)
    if item.checked~=nil then
        local d=p(22)
        local cx=right-d;local cy=r.y+math.floor((r.h-d)/2)
        self:panel(rect(cx,cy,d,d),item.radio and math.floor(d/2) or p(3))
        if item.checked then
            if item.radio then
                self:panel(rect(cx+p(5),cy+p(5),d-p(10),d-p(10)),p(6),BB.COLOR_BLACK)
            else
                self:text("✓",rect(cx,cy,d,d),19,false,"center")
            end
        end
        right=cx-p(8)
    elseif item.value then
        local vw=math.floor(r.w*.40)
        self:text(tostring(item.value),rect(right-vw,r.y,vw,r.h),15,false,"right",BB.COLOR_GRAY_6,true)
        right=right-vw-p(8)
    end
    self:text(item.text,rect(left,r.y,math.max(1,right-left),r.h),17,false,"left",BB.COLOR_BLACK,true)
    self:hit(r,function()
        if item.disabled then return end
        if not item.keep_open then UIManager:close(self) end
        if item.action then item.action(self) end
        if item.keep_open and not self.closed then self:updateItems() end
    end)
end
function Choice:footer()
    local g=self.g;local p=g.px
    local slot=p(78)
    self:iconButton("close",rect(g.w-g.margin-slot,g.footer_y,slot,g.bar),function() self:close() end,true,27)
    self:text(string.format("%d / %d",self.page,self.page_num),
        rect(g.margin+slot,g.footer_y,g.w-2*g.margin-2*slot,g.bar),14,false,"center")
    local h=g.bottom-g.top
    self:line(rect(g.track_x,g.top,p(1),h),BB.COLOR_GRAY)
    self:iconButton("up",rect(g.rail_x,g.top,g.rail,math.floor(h*.5)),function() self:onPrevPage() end,self.page>1,19)
    self:iconButton("down",rect(g.rail_x,g.top+math.floor(h*.5),g.rail,math.ceil(h*.5)),function() self:onNextPage() end,self.page<self.page_num,19)
end
function Choice:updateItems(position)
    if self.closed then return end
    if self.factory then
        self.item_table=self.factory()
        self.full_item_table=self.item_table
    end
    Surface.updateItems(self,position)
end
function Choice.show(title,rows,opts)
    opts=opts or {}
    local view=Choice:new{title=title,item_table=rows or {},factory=opts.factory,
        libraryx_filemanager_menu=opts.host,enable_search=false,show_back=true}
    Lifecycle.track(view)
    UIManager:show(view)
    return view
end
return Choice
