-- Standalone paginated LibraryX surface. No Menu, BookList, CoverMenu,
-- ListMenu or monkey patches of KOReader typography/layout.
local BB=require("ffi/blitbuffer")
local Device=require("device")
local Screen=Device.screen
local Font=require("ui/font")
local Geom=require("ui/geometry")
local InputContainer=require("ui/widget/container/inputcontainer")
local TextWidget=require("ui/widget/textwidget")
local TextBoxWidget=require("ui/widget/textboxwidget")
local ImageWidget=require("ui/widget/imagewidget")
local InputDialog=require("ui/widget/inputdialog")
local InfoMessage=require("ui/widget/infomessage")
local ButtonDialog=require("ui/widget/buttondialog")
local UIManager=require("ui/uimanager")
local util=require("util")
local Layout=require("libraryxlayout")
local Settings=require("libraryxsettings")
local Debug=require("libraryxdebug")
local L=require("libraryxi18n").t
local HostMenu=require("libraryxkoreadermenu")
local Icons=require("libraryxmenuicons")
local CoverCache=require("libraryxcovercache")
local CoverWorker=require("libraryxcoverworker")

local Surface=InputContainer:extend{
    covers_fullscreen=true, stop_events_propagation=true,
    enable_search=true, show_back=true, show_more=true, kind="catalog",
}
local black,white,gray,light=BB.COLOR_BLACK,BB.COLOR_WHITE,BB.COLOR_GRAY_6,BB.COLOR_GRAY
local icon_dir=(debug.getinfo(1,"S").source:sub(2):match("^(.*[/])") or "").."icons/"
local function rect(x,y,w,h) return {x=x,y=y,w=w,h=h} end
local function invoke(fn,...) if fn then return fn(...) end end
local function clean(s) return tostring(s or ""):gsub("[\r\n]+"," ") end
local function present(s) return s and s~="" end
local function splitTitle(s)
    local p,c=tostring(s or ""):match("^(.*)%s/%s([^/]+)$")
    return c or s,p
end
local function dispose(w) if w and w.free then pcall(w.free,w,true) end end
function Surface:clearPage()
    self.generation=(self.generation or 0)+1
    for _,obj in ipairs(self.paint_items or {}) do dispose(obj.widget) end
    for _,obj in ipairs(self.covers or {}) do dispose(obj.widget);dispose(obj.placeholder) end
    self.paint_items={}; self.covers={}; self.hits={}; self.lines={}; self.panels={}
    self.cover_submit=nil
end
function Surface:face(size)
    -- getFace itself scales by DPI; translate desired physical pixel height
    -- back to KOReader's logical font size so geometry is not scaled twice.
    local dpi=math.max(0.01,Screen:scaleBySize(100)/100)
    return Font:getFace("cfont",math.max(7,math.floor(self.g.px(size)/dpi+0.5)))
end
function Surface:text(value,r,size,bold,align,color,multiline)
    if not present(value) or r.w<2 or r.h<2 then return end
    local face=self:face(size)
    while face.size>r.h*.82 and size>6 do
        size=size-1
        face=self:face(size)
    end
    local maxh=r.h
    local widget
    if multiline then
        local line=math.ceil(face.size*1.16)
        if maxh>=line then
            widget=TextBoxWidget:new{
                text=clean(value),face=face,bold=bold==true,
                width=r.w,height=math.max(line,math.floor(maxh/line)*line),
                line_height=0.16,height_adjust=true,height_overflow_show_ellipsis=true,
                alignment=align or "left",fgcolor=color or black,
            }
        end
    end
    if not widget then
        widget=TextWidget:new{text=clean(value),face=face,bold=bold==true,
            padding=0,max_width=r.w,fgcolor=color or black}
    end
    local z=widget:getSize()
    local x=r.x
    if align=="center" then x=x+math.floor((r.w-z.w)/2)
    elseif align=="right" then x=x+r.w-z.w end
    local y=r.y+math.max(0,math.floor((r.h-z.h)/2))
    self.paint_items[#self.paint_items+1]={widget=widget,x=x,y=y}
end
function Surface:line(r,color)
    if r.w>0 and r.h>0 then self.lines[#self.lines+1]={r=r,color=color or light} end
end
function Surface:hit(r,tap,hold)
    self.hits[#self.hits+1]={r=r,tap=tap,hold=hold}
end
function Surface:icon(name,r,size,enabled)
    local n=math.min(r.w,r.h,self.g.px(size or 27))
    if n<1 then return end
    local w=ImageWidget:new{file=icon_dir..name..".svg",width=n,height=n,
        alpha=true,is_icon=true,dim=enabled==false}
    self.paint_items[#self.paint_items+1]={widget=w,x=r.x+math.floor((r.w-n)/2),y=r.y+math.floor((r.h-n)/2)}
end
function Surface:iconButton(name,r,fn,enabled,size)
    self:icon(name,r,size,enabled)
    if enabled~=false and fn then self:hit(r,fn) end
end
function Surface:button(label,r,fn,enabled,size)
    self:text(label,r,size or 27,false,"center",enabled==false and gray or black)
    if enabled~=false and fn then self:hit(r,fn) end
end
function Surface:panel(r,radius,fill)
    self.panels[#self.panels+1]={r=r,radius=radius,fill=fill}
end
function Surface:select(item)
    if self.onMenuSelect then return self:onMenuSelect(item) end
    return invoke(item.callback)
end
function Surface:hold(item)
    if self.onMenuHold then return self:onMenuHold(item) end
    return invoke(item.hold_callback or item.callback)
end
function Surface:close()
    if self.current_query then self:applySearch("");return end
    UIManager:close(self)
    if self.onNavBack then self.onNavBack() end
end
function Surface:closeLibrary()
    if self.onNavChange then self.onNavChange() end
    -- A close icon closes the library navigation stack; the back arrow
    -- closes only the current level.
    if self.onCloseLibrary then self:onCloseLibrary() else self:close() end
end
function Surface:dispatch(ges,held)
    if not ges or not ges.pos then return false end
    local x,y=ges.pos.x-(self.dimen.x or 0),ges.pos.y-(self.dimen.y or 0)
    self.last_tap={x=x,y=y}
    for i=#self.hits,1,-1 do
        local hit=self.hits[i]
        if Layout.hit(hit.r,x,y) then
            local action
            if held then action=hit.hold else action=hit.tap end
            if action then
                local ok,err=xpcall(action,debug.traceback)
                if not ok then
                    Debug.log("surface action failed",err)
                    UIManager:show(InfoMessage:new{text=L("internal_error").."\n"..tostring(err)})
                end
            end
            return true
        end
    end
    return held or y>=self.g.top
end
function Surface:swipe(ges)
    if ges.pos and ges.pos.y<self.g.top then return false end
    local dir=ges.direction
    if dir=="west" or dir=="north" then self:onGotoPage(self.page+1); return true
    elseif dir=="east" or dir=="south" then self:onGotoPage(self.page-1); return true end
    return true
end
function Surface:registerInput()
    local host=HostMenu.attach(self,self.libraryx_filemanager_menu)
    local all={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1}
    self:registerTouchZones({
        {id="libraryx_surface_tap",ges="tap",screen_zone=all,
          overrides=host and {"libraryx_koreader_menu_tap","libraryx_koreader_menu_ext_tap"} or nil,
          handler=function(ges) return self:dispatch(ges,false) end},
        {id="libraryx_surface_hold",ges="hold",screen_zone=all,
          handler=function(ges) return self:dispatch(ges,true) end},
        {id="libraryx_surface_swipe",ges="swipe",screen_zone=all,
          overrides=host and {"libraryx_koreader_menu_swipe","libraryx_koreader_menu_ext_swipe"} or nil,
          handler=function(ges) return self:swipe(ges) end},
    })
    if Device:hasKeys() then
        self.key_events.Back={{"Back"}}
        self.key_events.NextPage={{"Right"},{"Down"},{"LPgFwd"},{"RPgFwd"}}
        self.key_events.PrevPage={{"Left"},{"Up"},{"LPgBack"},{"RPgBack"}}
    end
end
function Surface:onBack() self:close(); return true end
function Surface:onNextPage() self:onGotoPage(self.page+1); return true end
function Surface:onPrevPage() self:onGotoPage(self.page-1); return true end
function Surface:init()
    self.item_table=self.item_table or {}
    self.full_item_table=self.item_table
    self.page=1; self.generation=0; self.closed=false
    self:registerInput()
    self:updateItems(1)
end
function Surface:header()
    local g=self.g;local p=g.px;local m=g.margin;local b=g.bar
    self:panel(rect(m,m,g.w-2*m,g.panel_bottom-m),p(6))
    self:panel(rect(m,g.footer_y,g.w-2*m,b),p(14))
    local left=rect(m,m,p(64),b)
    local name=self.root_view and "library" or
        (self.libraryx_header_left_icon=="appbar.menu" and "menu" or "back")
    local back=self.libraryx_header_left_callback or function() if self.current_query or not self.root_view or self.show_back~=false then self:close() end end
    self:iconButton(name,left,back,true,29)
    self:hit(left,back,function() if self.onRootTap then self:onRootTap() end end)
    local right=rect(g.w-m-p(76),m,p(76),b)
    if self.enable_search~=false then
        self:iconButton("search",right,function()
            if self.onSearchTap then self:onSearchTap() else self:showSearchDialog() end
        end,true,29)
    end
    local r=rect(m+p(70),m,right.x-m-p(76),b)
    local title,parent=splitTitle(self.title)
    if self.current_query then title=title.." · "..self.current_query end
    if parent then
        self:text(parent,rect(r.x,r.y+g.px(4),r.w,math.floor(b*.40)),12,false,"left",gray)
        self:text(title,rect(r.x,r.y+math.floor(b*.40),r.w,math.floor(b*.55)),16,false,"left")
    else self:text(title,r,16,false,"left") end
    self:hit(r,back,function() if self.onRootTap then self:onRootTap() end end)
    self:line(rect(m+p(25),g.top-2,g.w-2*m-p(50),math.max(1,p(1))),light)
end
function Surface:footer()
    local g=self.g;local p=g.px;local m=g.margin;local y=g.footer_y;local b=g.bar
    local slot=p(78)
    if self.show_more~=false or self.root_view then
        self:iconButton(self.footer_more_icon or "more",rect(m,y,slot,b),function()
            if self.onMoreTap then self:onMoreTap() else self:showViewOptions() end
        end,true,25)
    end
    self:iconButton("close",rect(g.w-m-slot,y,slot,b),function() self:closeLibrary() end,true,27)
    local center=rect(m+slot,y,g.w-2*m-2*slot,b)
    local label=self.sort_label or self.footer_label or L("sort_default")
    if label=="" then label=L("sort_default") end
    local total=self.total_count and self.total_count() or #self.item_table
    local status=self.root_view and tostring(total) or
        string.format("%d–%d / %d",self.first<=self.last and self.first or 0,self.last,#self.item_table)
    if self.block_total then status=string.format("%d–%d / %d · %d/%d",self.block_first,self.block_last,self.block_count,self.block,self.block_total) end
    self:text(L("sort"),rect(center.x,y+p(5),center.w,p(20)),13,false,"center")
    self:text(label,rect(center.x,y+p(25),center.w,p(20)),14,false,"center")
    self:text(status,rect(center.x,y+p(47),center.w,p(18)),12,false,"center")
    self:hit(center,function()
        if self.onSortTap then self:onSortTap()
        elseif self.onStatusTap then self:onStatusTap()
        else self:showPageDialog() end
    end,function() self:showPageDialog() end)

    -- The right strip is part of the list panel, not the bottom toolbar.
    local rail=rect(g.rail_x,g.top,g.rail,g.bottom-g.top)
    local rh=rail.h
    self:line(rect(g.track_x,g.top,p(1),rh-p(15)),light)
    self:iconButton("home",rect(rail.x,rail.y,rail.w,p(65)),function()
        if self.onRootTap then self:onRootTap() end
    end,true,27)
    local upper=rect(rail.x,rail.y+math.floor(rh*.18),rail.w,math.floor(rh*.30))
    local lower=rect(rail.x,rail.y+math.floor(rh*.64),rail.w,math.floor(rh*.29))
    self:iconButton("up",upper,function() self:onPrevPage() end,self.page>1,19)
    self:iconButton("down",lower,function() self:onNextPage() end,self.page<self.page_num,19)
    self:hit(upper,function() self:onPrevPage() end,function() self:onGotoPage(1) end)
    self:hit(lower,function() self:onNextPage() end,function() self:onGotoPage(self.page_num) end)
    if self.onAlphabetTap then
        -- Optional existing LibraryX alphabet jump: hold the home icon.
        self:hit(rect(rail.x,rail.y,rail.w,p(65)),function()
            if self.onRootTap then self:onRootTap() end
        end,function() self:onAlphabetTap() end)
    end
    if self.page_num>1 then
        local h=rh-p(15)
        local thumb=math.max(p(16),math.floor(h*self.g.capacity/#self.item_table))
        local ty=g.top+math.floor((h-thumb)*(self.page-1)/(self.page_num-1))
        self:line(rect(g.track_x-p(2),ty,p(3),thumb),gray)
    end
end
function Surface:catalogRow(item,r)
    local p=self.g.px
    local details=item.mandatory
    if item.mandatory_func then
        local ok,value=pcall(item.mandatory_func)
        if ok then details=value end
    end
    if item.libraryx_subtitle then
        details=present(details) and (tostring(details)..", "..item.libraryx_subtitle) or item.libraryx_subtitle
    end
    local icon=item.libraryx_outline or "folder"
    if self.view_mode=="tile" then
        local th=math.floor(r.h*.24)
        local ih=math.floor(r.h*.55)
        self:text(item.text,rect(r.x+p(4),r.y+p(2),r.w-p(8),th),16,false,"center",black,true)
        self:icon(icon,rect(r.x+p(3),r.y+th,r.w-p(6),ih),50)
        if present(details) then self:text(tostring(details),rect(r.x+p(4),r.y+th+ih,r.w-p(8),r.h-th-ih-p(2)),13,false,"center",gray,true) end
        self:line(rect(r.x+r.w-1,r.y,1,r.h),light)
        self:line(rect(r.x,r.y+r.h-1,r.w,1),light)
    else
        local iw=p(76)
        self:icon(icon,rect(r.x,r.y,iw,r.h),36)
        local tx=r.x+iw+p(10);local tw=math.max(1,r.w-iw-p(14))
        if present(details) and self.view_mode~="simple" then
            self:text(item.text,rect(tx,r.y+p(2),tw,math.floor(r.h*.45)),18,false,"left",black,true)
            self:text(tostring(details),rect(tx,r.y+math.floor(r.h*.50),tw,math.floor(r.h*.44)),14,false,"left",gray,true)
        else
            local suffix=present(details) and "  ("..tostring(details)..")" or ""
            self:text(item.text..suffix,rect(tx,r.y,tw,r.h),18,false,"left",black,true)
        end
    end
    self:hit(r,function() self:select(item) end,function() self:hold(item) end)
end
function Surface:coverRect(r)
    local p=self.g.px
    if self.view_mode=="simple" then return nil end
    if self.view_mode=="tile" then
        local titleh=p(41)
        local ch=math.max(1,math.min(p(168),r.h-titleh-p(3)))
        local cw=math.max(1,math.min(r.w-p(14),math.floor(ch*2/3)))
        return rect(r.x+math.floor((r.w-cw)/2),r.y+titleh,cw,ch)
    end
    local ch=math.max(1,r.h-p(5))
    local cw=math.min(math.floor(ch*2/3),math.floor(r.w*.25))
    return rect(r.x,r.y+p(2),math.max(1,cw),ch)
end
function Surface:bookRow(item,r)
    local g=self.g;local p=g.px;local mode=self.view_mode
    local b=item.libraryx_book or {}
    local meta=(self.libraryx_display_metadata or {})[item.path] or {}
    local title=meta.title or b.title or item.text or ""
    local author=meta.authors or b.authors or ""
    local genres=meta.genres or ""
    local context=meta.card_context or ""
    if present(genres) then context=(present(context) and context..", " or "")..genres end
    local series=meta.series or b.series
    if present(series) and not context:find(series,1,true) then context=(present(context) and context..", " or "")..series end
    local progress=tonumber(b.percent_finished)
    local progress_label=progress and string.format("%d%%",math.floor(math.max(0,math.min(1,progress))*100+.5)) or ""
    local file_info=item.mandatory or ""
    if Settings.showFileInfo() and present(b.format) then file_info=b.format:upper().." "..file_info end
    local last_read=tonumber(b.last_read_at)
    local read_info=progress_label
    if last_read and last_read>0 then
        local date=os.date("%Y-%m-%d",last_read)
        if date==os.date("%Y-%m-%d") then date=L("today").." "..os.date("%H:%M",last_read)
        elseif date==os.date("%Y-%m-%d",os.time()-86400) then date=L("yesterday").." "..os.date("%H:%M",last_read) end
        local precise=progress and string.format("%.2f%%",math.max(0,math.min(1,progress))*100) or ""
        read_info=date.." "..precise
    end
    local fs=g.font_scale
    local small=14*fs
    local normal=18*fs
    local cover,options
    if mode=="tile" then
        local titleh=p(41)
        self:text(title,rect(r.x+p(3),r.y,r.w-p(6),titleh),16*fs,false,"center",black,true)
        cover=self:coverRect(r)
        local overlay=math.min(p(56),math.floor(cover.h*.45))
        local ty=cover.y+cover.h-overlay
        self:text(author,rect(cover.x+p(3),ty,cover.w-p(6),math.floor(overlay/3)),small,false,"left",white)
        self:text(context,rect(cover.x+p(3),ty+math.floor(overlay/3),cover.w-p(6),math.floor(overlay/3)),small,false,"left",white)
        self:text(Settings.showFileInfo() and tostring(b.format or ""):upper().." "..progress_label or progress_label,rect(cover.x+p(3),ty+2*math.floor(overlay/3),cover.w-p(6),math.floor(overlay/3)),12*fs,false,"left",white)
        options=rect(r.x+r.w-p(22),r.y+r.h-p(45),p(22),p(45))
        self:line(rect(r.x+r.w-1,r.y,1,r.h),light)
        self:line(rect(r.x,r.y+r.h-1,r.w,1),light)
    elseif mode=="simple" then
        local iw=p(72)
        self:icon("book",rect(r.x,r.y,iw,r.h),31)
        local tx=r.x+iw+p(5);local tw=math.max(1,r.x+r.w-p(38)-tx)
        self:text(title,rect(tx,r.y+p(4),tw,math.floor(r.h*.47)),normal,false,"left",black,true)
        self:text(author,rect(tx,r.y+math.floor(r.h*.50),math.floor(tw*.72),math.floor(r.h*.40)),small,false,"left",gray,true)
        self:text(progress_label,rect(tx+math.floor(tw*.72),r.y+math.floor(r.h*.50),math.ceil(tw*.28),math.floor(r.h*.40)),small,false,"right",gray)
        options=rect(r.x+r.w-p(40),r.y,p(38),r.h)
    else
        cover=self:coverRect(r)
        local tx=cover.x+cover.w+p(4)
        local tw=math.max(1,r.x+r.w-p(40)-tx)
        local titleh=math.floor(r.h*.40)
        self:text(title,rect(tx,r.y+p(4),tw,titleh),normal,false,"left",black,true)
        local mh=math.max(1,math.floor((r.h-titleh-p(5))/3))
        self:text(author,rect(tx,r.y+titleh,tw,mh),small,false,"left",gray)
        self:text(context,rect(tx,r.y+titleh+mh,tw,mh),small,false,"left",gray)
        local lw=read_info~="" and math.floor(tw*.40) or tw
        self:text(file_info,rect(tx,r.y+titleh+2*mh,lw,mh),small,false,"left",gray)
        self:text(read_info,rect(tx+lw,r.y+titleh+2*mh,tw-lw,mh),small,false,"right",gray)
        options=rect(r.x+r.w-p(40),r.y+math.floor(r.h*.50),p(38),math.floor(r.h*.50))
    end
    if cover then
        self.covers[#self.covers+1]={r=cover,path=item.path,widget=nil,
            tile_overlay=mode=="tile" and math.min(p(56),math.floor(cover.h*.45)) or nil,
            placeholder=ImageWidget:new{file=icon_dir.."book.svg",width=p(40),height=p(40),alpha=true,is_icon=true}}
    end
    self:hit(r,function() self:select(item) end,function() self:hold(item) end)
    self:iconButton("more",options,function() self:hold(item) end,true,16)
end
function Surface:showPageDialog()
    local dialog
    dialog=InputDialog:new{title=string.format("%s 1–%d",L("goto_page"),self.page_num),
        input=tostring(self.page),input_type="number",buttons={{
            {text=L("cancel"),callback=function() UIManager:close(dialog) end},
            {text=L("done"),is_enter_default=true,callback=function()
                local p=tonumber(dialog:getInputText()); UIManager:close(dialog)
                if p then self:onGotoPage(p) end
            end},
        }}}
    require("libraryxlifecycle").track(dialog)
    UIManager:show(dialog); dialog:onShowKeyboard()
end
function Surface:setViewMode(mode)
    if mode~="simple" then Settings.set("tile_preference",mode=="tile") end
    Settings.set("view_mode",mode)
    for view in UIManager:topdown_widgets_iter() do
        if not view.closed and (view.kind=="catalog" or view.kind=="books" or view.kind=="mixed") and view.g and view.item_table then
            view.view_mode=mode
            view:updateItems()
        end
    end
    if self.onNavChange then self.onNavChange() end
end
function Surface:showViewOptions(extra)
    local function change(mode) self:setViewMode(mode) end
    local rows={
        {outline="filter",text=L("data_filters"),callback=function()
            if self.onFiltersTap then self:onFiltersTap() else self:showSearchDialog() end
        end},
        {text=L("show_metadata"),toggle=self.view_mode~="simple",callback=function()
            change(self.view_mode=="simple" and (Settings.get("tile_preference") and "tile" or "metadata") or "simple")
        end},
        {text=L("view_tile"),toggle=self.view_mode=="tile",disabled=self.view_mode=="simple",
            callback=function() change(self.view_mode=="tile" and "metadata" or "tile") end},
    }
    if self.onClearFilters then
        table.insert(rows,2,{outline="filter",text=L("clear_filters"),callback=self.onClearFilters})
    end
    if self.onViewSettings then
        rows[#rows+1]={text=L("settings"),outline="settings",callback=self.onViewSettings}
    end
    for _,row in ipairs(extra or {}) do rows[#rows+1]=row end
    require("libraryxpopup").showRows(rows)
end
function Surface:applyCachedCover(c,v)
    if not v or v.empty then return false end
    local ok,img=pcall(CoverCache.image,v)
    if not ok or not img then return false end
    local created
    local good,w=pcall(function()
        local w=ImageWidget:new{image=img,image_disposable=true,
            scale_factor=1,width=c.r.w,height=c.r.h}
        created=w;w:getSize();return w
    end)
    if good then c.widget=w;return true end
    if created then dispose(created) else pcall(img.free,img) end
    return false
end
function Surface:prefetchCovers()
    local entries={}
    if self.view_mode=="simple" or self.page>=self.page_num then return entries end
    local first=self.page*self.g.capacity+1
    local last=math.min(#self.item_table,first+self.g.capacity-1)
    for i=first,last do
        local item=self.item_table[i]
        if item.libraryx_book then
            local r=self:coverRect(Layout.item(self.g,i-first+1))
            local req=CoverCache.request(item.path,r.w,r.h)
            if req and not CoverCache.lookup(req) then entries[#entries+1]={req=req} end
        end
    end
    return entries
end
function Surface:queueCovers()
    if #self.covers==0 then CoverWorker.cancel(self);return end
    local generation=self.generation
    local missing={}
    -- Cached covers are attached before the initial paint, not on nextTick.
    for _,c in ipairs(self.covers) do
        local req=CoverCache.request(c.path,c.r.w,c.r.h)
        if req then
            local v=CoverCache.lookup(req)
            if v then self:applyCachedCover(c,v)
            else missing[#missing+1]={req=req,cover=c} end
        end
    end
    self.cover_submit=function()
        if self.closed or generation~=self.generation then return end
        if UIManager:getTopmostVisibleWidget()~=self then return end
        self.cover_submit=nil
        CoverWorker.submit(self,generation,missing,function(entry,v)
            if self.closed or generation~=self.generation then return false end
            return self:applyCachedCover(entry.cover,v)
        end,function() return self:prefetchCovers() end)
    end
    UIManager:nextTick(function() if self.cover_submit then self.cover_submit() end end)
end
function Surface:updateItems(select_number)
    if self.closed then return end
    self:clearPage()
    local oldcap=self.g and self.g.capacity
    self.view_mode=self.kind=="choice" and "simple" or Settings.get("view_mode")
    self.g=Layout.make(Screen:getWidth(),Screen:getHeight(),self.kind,self.view_mode,
        Settings.listDensity(),Settings.fontScale(),self.root_view)
    self.dimen=Geom:new{x=0,y=0,w=self.g.w,h=self.g.h}
    self.perpage=self.g.capacity; self.files_per_page=self.g.capacity
    local wanted=select_number and math.ceil(math.max(1,select_number)/self.g.capacity) or self.page
    if not select_number and oldcap and oldcap~=self.g.capacity then
        wanted=math.ceil(((self.page-1)*oldcap+1)/self.g.capacity)
    end
    self.page,self.page_num,self.first,self.last=Layout.page(#self.item_table,self.g.capacity,wanted)
    self:header()
    for i=self.first,self.last do
        local item=self.item_table[i]; local r=Layout.item(self.g,i-self.first+1)
        if item.libraryx_book then self:bookRow(item,r) else self:catalogRow(item,r) end
    end
    if #self.item_table==0 then
        self:text(L("empty_library"),rect(self.g.content_x,self.g.top,self.g.content_w,self.g.bottom-self.g.top),17,false,"center",gray)
    end
    self:footer()
    self:queueCovers()
    UIManager:setDirty(self,"ui",self.dimen)
    Debug.log("surface",self.kind,self.view_mode,tostring(self.title),"page="..self.page,"items="..#self.item_table)
end
function Surface:switchItemTable(title,items,position)
    if title then self.title=title end
    if items then self.item_table=items end
    self:updateItems(position or 1)
end
function Surface:onGotoPage(page)
    local p=Layout.page(#self.item_table,self.g.capacity,page)
    if p~=self.page then self.page=p;self:updateItems();if self.onNavChange then self.onNavChange() end end
    return true
end
function Surface:applySearch(query)
    query=query or ""
    query=tostring(query):gsub("^%s+",""):gsub("%s+$","")
    self.current_query=query~="" and query or nil
    local found={}
    if query=="" then found=self.full_item_table
    else
        local needle=util.stringLower(query)
        for _,item in ipairs(self.full_item_table) do
            local hay=util.stringLower(item.libraryx_search_text or item.text or "")
            if hay and hay:find(needle,1,true) then found[#found+1]=item end
        end
    end
    self:switchItemTable(nil,found,1)
    if self.onNavChange then self.onNavChange() end
end
function Surface:replaceItems(items,metadata)
    self.full_item_table=items
    if metadata then self.libraryx_display_metadata=metadata end
    self:applySearch(self.current_query or "")
end
function Surface:showSearchDialog()
    local dialog
    dialog=InputDialog:new{title=L("search"),input=self.current_query or "",buttons={{
        {text=L("cancel"),callback=function() UIManager:close(dialog) end},
        {text=L("search"),is_enter_default=true,callback=function()
            local q=dialog:getInputText();UIManager:close(dialog);self:applySearch(q)
        end},
    },{{text=L("clear_search"),callback=function() UIManager:close(dialog);self:applySearch("") end}}}}
    require("libraryxlifecycle").track(dialog)
    UIManager:show(dialog);dialog:onShowKeyboard()
end
function Surface:paintTo(bb,x,y)
    if self.closed then return end
    if self.cover_submit then UIManager:nextTick(function() if self.cover_submit then self.cover_submit() end end) end
    self.dimen.x=x;self.dimen.y=y
    bb:paintRect(x,y,self.g.w,self.g.h,white)
    for _,panel in ipairs(self.panels) do
        local r=panel.r
        if panel.fill then bb:paintRoundedRect(x+r.x,y+r.y,r.w,r.h,panel.fill,panel.radius)
        else bb:paintBorder(x+r.x,y+r.y,r.w,r.h,self.g.px(1),light,panel.radius) end
    end
    for _,l in ipairs(self.lines) do local r=l.r;bb:paintRect(x+r.x,y+r.y,r.w,r.h,l.color) end
    for _,c in ipairs(self.covers) do
        local r=c.r
        if c.widget then c.widget:paintTo(bb,x+r.x,y+r.y)
        else
            bb:paintRoundedRect(x+r.x,y+r.y,r.w,r.h,BB.COLOR_DARK_GRAY,self.g.px(3))
            if c.placeholder then
                local sz=c.placeholder:getSize()
                if sz.w<=r.w and sz.h<=r.h then
                    c.placeholder:paintTo(bb,x+r.x+math.floor((r.w-sz.w)/2),y+r.y+math.floor((r.h-sz.h)/2))
                end
            end
        end
        if c.tile_overlay then
            bb:paintRect(x+r.x,y+r.y+r.h-c.tile_overlay,r.w,c.tile_overlay,BB.COLOR_GRAY_5)
        end
    end
    for _,obj in ipairs(self.paint_items) do obj.widget:paintTo(bb,x+obj.x,y+obj.y) end
end
function Surface:onSetDimensions()
    self:updateTouchZonesOnScreenResize({w=Screen:getWidth(),h=Screen:getHeight()})
    self:updateItems()
end
function Surface:onCloseWidget()
    self.closed=true;CoverWorker.cancel(self);self:clearPage()
    self.full_item_table=nil;self.item_table=nil;self.libraryx_display_metadata=nil;self.libraryx_source_books=nil
    UIManager:setDirty(nil,"ui",self.dimen)
end
return Surface
