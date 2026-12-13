-- E-Ink book information: cover at left, centered title/author at right,
-- body metadata underneath, independent bottom action strip.
local BB=require("ffi/blitbuffer")
local Device=require("device")
local Screen=Device.screen
local UIManager=require("ui/uimanager")
local InputContainer=require("ui/widget/container/inputcontainer")
local Surface=require("libraryxsurface")
local Layout=require("libraryxlayout")
local Geom=require("ui/geometry")
local Font=require("ui/font")
local TextBoxWidget=require("ui/widget/textboxwidget")
local ImageWidget=require("ui/widget/imagewidget")
local CenterContainer=require("ui/widget/container/centercontainer")
local FrameContainer=require("ui/widget/container/framecontainer")
local ScrollableContainer=require("ui/widget/container/scrollablecontainer")
local VerticalGroup=require("ui/widget/verticalgroup")
local HorizontalGroup=require("ui/widget/horizontalgroup")
local VerticalSpan=require("ui/widget/verticalspan")
local HorizontalSpan=require("ui/widget/horizontalspan")
local util=require("util")
local Settings=require("libraryxsettings")
local Metadata=require("libraryxmetadata")
local L=require("libraryxi18n").t
local KOReaderMenu=require("libraryxkoreadermenu")
local BookDetails=Surface:extend{kind="details",covers_fullscreen=true,stop_events_propagation=true}
local function rect(x,y,w,h) return {x=x,y=y,w=w,h=h} end
local function present(x) return x and x~="" end

function BookDetails:init()
    self.closed=false
    self:clearPage()
    self.g=Layout.make(Screen:getWidth(),Screen:getHeight(),"catalog","simple",nil,100,false)
    local g=self.g;local p=g.px
    local m=g.margin
    self.dimen=Geom:new{x=0,y=0,w=g.w,h=g.h}
    local body_width=g.w-2*m-p(20)
    local body_height=g.panel_bottom-m-p(16)
    local function face(n,scale) return self:face(n*(scale or 100)/100) end
    local function text(s,w,n,align,scale)
        return TextBoxWidget:new{text=tostring(s or ""),width=w,face=face(n,scale),
            alignment=align or "left",line_height=.18}
    end
    local function add(group,s,w,n,align,scale,gap)
        if present(s) then
            if #group>0 then table.insert(group,VerticalSpan:new{width=p(gap or 12)}) end
            table.insert(group,text(s,w,n,align,scale))
        end
    end
    local book=self.book or {}
    local body=VerticalGroup:new{align="left"}
    local has_cover=self.cover_image~=nil
    local title_w=has_cover and math.floor(body_width*.51)-p(12) or body_width
    local heading=VerticalGroup:new{align="center"}
    add(heading,book.title,title_w,24,"center",Settings.detailsTitleScale())
    add(heading,book.authors and book.authors:gsub("\n",", "),title_w,20,"center",Settings.detailsBodyScale(),22)
    if has_cover then
        local cw=math.floor(body_width*.47*Settings.detailsCoverScale()/100)
        cw=math.max(p(60),math.min(cw,math.floor(body_width*.50)))
        local ch=math.min(math.floor(cw*1.48),math.floor(body_height*.72))
        local cover=ImageWidget:new{image=self.cover_image,image_disposable=true,
            scale_factor=0,width=cw,height=ch}
        local header=HorizontalGroup:new{align="center",
            CenterContainer:new{dimen=Geom:new{w=math.floor(body_width*.49),h=ch+p(16)},cover},
            HorizontalSpan:new{width=p(8)},
            heading}
        table.insert(body,header)
    else
        table.insert(body,VerticalSpan:new{width=p(16)})
        table.insert(body,heading)
        table.insert(body,VerticalSpan:new{width=p(28)})
    end
    local description=book.description
    if present(description) then
        add(body,util.htmlToPlainTextIfHtml(description),body_width,17,"left",Settings.detailsBodyScale(),20)
    end
    if Settings.detailsShowMetadata() then
        local list=Metadata.series(book)
        local labels={}
        for _,v in ipairs(list) do labels[#labels+1]=v.path..(v.number_text and " • "..v.number_text or v.number and " • "..v.number or "") end
        if #labels>0 then add(body,table.concat(labels,"\n"),body_width,17,"left",Settings.detailsBodyScale(),22) end
        if book.original_series then
            local raw={}
            for _,v in ipairs(book.original_series) do raw[#raw+1]=v.path end
            add(body,L("metadata_original_series")..": "..table.concat(raw,"; "),body_width,15,"left",Settings.detailsBodyScale(),12)
        end
        for _,a in ipairs(book.author_metadata or {}) do
            if present(a.nickname) then add(body,L("metadata_nickname")..": "..a.name.." — "..a.nickname,body_width,15,"left",Settings.detailsBodyScale(),8) end
            if present(a.file_as) and a.file_as~=a.name then add(body,L("metadata_sort_name")..": "..a.file_as,body_width,15,"left",Settings.detailsBodyScale(),8) end
        end
    end
    if Settings.detailsShowGenres() and present(book.genres) then
        add(body,book.genres:gsub("\n",", "),body_width,17,"left",Settings.detailsBodyScale(),22)
    end
    if Settings.detailsShowMetadata() then
        local props={}
        for _,k in ipairs{"date","publication_year","publisher","isbn","identifier","version"} do
            if present(book[k]) then props[#props+1]=L("metadata_"..k)..": "..book[k] end
        end
        if present(book.language) then props[#props+1]='"'..book.language:upper()..'"' end
        if book.filesize and book.filesize>0 then props[#props+1]=util.getFriendlySize(book.filesize) end
        if #props>0 then add(body,table.concat(props,"\n"),body_width,17,"left",Settings.detailsBodyScale(),22) end
        if book.metadata_error then add(body,L("metadata_fallback")..": "..book.metadata_error,body_width,14,"left",Settings.detailsBodyScale(),12) end
    end
    if Settings.detailsShowPath() then
        add(body,book.path,body_width,16,"left",Settings.detailsBodyScale(),32)
    end
    self.scroll_widget=ScrollableContainer:new{dimen=Geom:new{w=g.w-2*m-p(16),h=body_height},
        show_parent=self,body}
    self.cropping_widget=self.scroll_widget
    self[1]=self.scroll_widget
    self:panel(rect(m,m,g.w-2*m,g.panel_bottom-m),p(6))
    self:panel(rect(m,g.footer_y,g.w-2*m,g.bar),p(14))
    local slot=p(78)
    self:iconButton("book",rect(m,g.footer_y,slot,g.bar),function()
        if self.on_read then self.on_read() end
    end,true,32)
    self:iconButton("favorite",rect(m+slot,g.footer_y,g.w-2*m-2*slot,g.bar),function()
        if self.on_favorites then self.on_favorites() end
    end,true,31)
    self:iconButton("close",rect(g.w-m-slot,g.footer_y,slot,g.bar),function() self:onClose() end,true,27)
    -- ScrollableContainer handles body gestures first; the footer owns only
    -- its dedicated touch strip. Preserve the native KOReader menu bridge.
    KOReaderMenu.attach(self,self.libraryx_filemanager_menu)
    self:registerTouchZones({{id="libraryx_details_footer",ges="tap",
        screen_zone={ratio_x=0,ratio_y=g.footer_y/g.h,ratio_w=1,ratio_h=1-g.footer_y/g.h},
        handler=function(ges) return self:dispatch(ges,false) end}})
    if Device:hasKeys() then self.key_events.Close={{"Back"}} end
end
function BookDetails:paintTo(bb,x,y)
    Surface.paintTo(self,bb,x,y)
    self.scroll_widget:paintTo(bb,x+self.g.margin+self.g.px(8),y+self.g.margin+self.g.px(8))
end
function BookDetails:onClose() UIManager:close(self);return true end
function BookDetails:onMultiSwipe() return self:onClose() end
function BookDetails:onSetDimensions()
    -- Cover ownership transfers to the image widget. Reopen after rotation
    -- rather than rebuilding with a freed cover bitmap.
    self:onClose()
end
function BookDetails:onCloseWidget()
    if self.scroll_widget then self.scroll_widget:onCloseWidget();self.scroll_widget:free() end
    Surface.onCloseWidget(self)
end
return BookDetails
