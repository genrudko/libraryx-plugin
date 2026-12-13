-- ReaderX only wraps the live ReaderUI instance. No modifications to KOReader
-- source files, global classes, saved book typography, or LibraryX.
local WidgetContainer=require("ui/widget/container/widgetcontainer")
local UI=require("ui/uimanager")
local Device=require("device")
local Screen=Device.screen
local BB=require("ffi/blitbuffer")
local Geom=require("ui/geometry")
local Font=require("ui/font")
local Text=require("ui/widget/textwidget")
local Event=require("ui/event")
local Layout=require("readerxlayout")
local Sync=require("readerxsync")
local SyncControl=require("readerxsynccontrol")
local Network=require("ui/network/manager")
local Image=require("ui/widget/imagewidget")
local logger=require("logger")
local R=WidgetContainer:extend{ name="readerx", is_doc_only=true }
local function setting(k,d) return G_reader_settings:readSetting("readerx_"..k,d) end
local function save(k,v) G_reader_settings:saveSetting("readerx_"..k,v);G_reader_settings:flush() end
local function ru() return tostring(G_reader_settings:readSetting("language","en")):lower():sub(1,2)=="ru" end
local function l(a,b) return ru() and a or b end
local function finite(n) n=tonumber(n);return n and n==n and n or nil end
local function safe(obj,key,...)
    if obj and type(obj[key])=="function" then
        local ok,a,b=pcall(obj[key],obj,...)
        if ok then return a,b end
    end
end
function R:init()
    self.texts={};self.status_images={};self.patches={}
    self.show_wifi=setting("show_wifi",true)
    self.show_sync=setting("show_sync",true)
    local interval=tonumber(setting("sync_interval",0)) or 0
    self.sync_interval=interval==interval and math.max(0,math.min(120,math.floor(interval))) or 0
    self.sync_wifi_mode=setting("sync_wifi_mode","online")
    if self.sync_wifi_mode~="temporary" and self.sync_wifi_mode~="leave_on" then self.sync_wifi_mode="online" end
    self.sync_control=SyncControl.new{reader=self,device=Device,network=Network,ui=UI,
        networkConnecting=function() UI:broadcastEvent(Event:new("NetworkConnecting")) end,
        captureWifiPreference=function()
            return {memory=Network.wifi_was_on,saved=G_reader_settings:readSetting("wifi_was_on")}
        end,
        restoreWifiPreference=function(pref)
            if not pref then return end
            Network.wifi_was_on=pref.memory
            if pref.saved==nil then G_reader_settings:delSetting("wifi_was_on")
            else G_reader_settings:saveSetting("wifi_was_on",pref.saved) end
        end,
        notify=function(ok,success,total,reason)
            local msg
            if ok then msg=l("Позиция отправлена. Wi-Fi выключается.","Position sent. Turning Wi-Fi off.")
            elseif reason=="network" then msg=l("Не удалось подключиться к сети. Позиция не отправлена.","Connection failed. Position not sent.")
            else msg=l("Отправка не подтверждена: ","Push not confirmed: ")..tostring(success).."/"..tostring(total) end
            UI:show(require("ui/widget/infomessage"):new{text=msg,timeout=4})
        end}
    self.enabled=setting("enabled",true)
    self.scale=tonumber(setting("scale",100)) or 100
    self.scale=math.max(80,math.min(130,self.scale))
    self.subchapter_ticks=setting("subchapter_ticks",true)
    self.spacing={}
    for _,k in ipairs{"top_edge","bottom_edge","top_gap","bottom_gap"} do
        self.spacing[k]=Layout.offset(setting(k,nil),nil)
    end
    if self.ui and self.ui.menu then self.ui.menu:registerToMainMenu(self);self.ui.menu.tab_item_table=nil end
end
function R:geometry()
    return Layout.make(Screen:getWidth(),Screen:getHeight(),self.scale,self.spacing)
end
function R:freeText()
    for _,v in pairs(self.texts or {}) do v.widget:free() end
    self.texts={}
    for _,v in pairs(self.status_images or {}) do v.widget:free() end
    self.status_images={}
end
function R:face(g)
    local dpi=math.max(.01,Screen:scaleBySize(100)/100)
    local size=math.max(6,math.floor(g.font/dpi+.5))
    return safe(Font,"getFace","NotoSerif-Regular.ttf",size) or Font:getFace("cfont",size)
end
function R:widget(key,value,limit,g)
    value=tostring(value or "")
    local old=self.texts[key]
    local sig=value.."\0"..tostring(limit).."\0"..g.font
    if old and old.sig==sig then return old.widget end
    if old then old.widget:free() end
    local widget=Text:new{text=value,face=self:face(g),padding=0,
        max_width=limit,fgcolor=BB.COLOR_BLACK}
    self.texts[key]={sig=sig,widget=widget}
    return widget
end
function R:data()
    local d=self.ui.document
    local f=self.view.footer
    local props=self.ui.doc_props or {}
    local p=finite(f.pageno) or finite(self.ui.rolling and self.ui.rolling.current_page)
        or finite(safe(d,"getCurrentPage")) or 1
    local total=finite(f.pages) or finite(safe(d,"getPageCount")) or 1
    p=math.max(1,math.min(total,math.floor(p)))
    -- Absolute page numbers match the entire-book ruler and GotoPercent.
    -- Cache chapter calculations until the page/TOC changes.
    local chapter=self.chapter_data
    if not chapter or chapter.page~=p or chapter.total~=total then
        local done=finite(safe(self.ui.toc,"getChapterPagesDone",p))
        local count=finite(safe(self.ui.toc,"getChapterPageCount",p))
        chapter={page=p,total=total,title=safe(self.ui.toc,"getTocTitleByPage",p),
            current=done and done+1,count=count and count>0 and count or nil}
        self.chapter_data=chapter
    end
    local battery
    if Device:hasBattery() then battery=finite(safe(Device:getPowerDevice(),"getCapacity")) end
    return {title=props.title or props.display_title or self.ui.document.file:match("([^/]+)$"),
        author=props.authors,progress=p/math.max(1,total),
        page=p,total=total,chapter=chapter.title,chapter_page=chapter.current,
        chapter_total=chapter.count,battery=battery,
        clock=os.date("%H:%M"),decimal_comma=ru()}
end
function R:paintHeader(bb,x,y)
    if not self.active then return end
    local g=self:geometry()
    local props=self.ui.doc_props or {}
    local data=Layout.labels{title=props.title or props.display_title or self.ui.document.file:match("([^/]+)$"),author=props.authors}
    local corner=g.px(24)
    local widget=self:widget("header",data.header,g.w-2*corner,g)
    local s=widget:getSize()
    -- Leave corners alone, preserving the native bookmark dogear.
    bb:paintRect(x+corner,y,g.w-2*corner,g.header,BB.COLOR_WHITE)
    widget:paintTo(bb,x+math.floor((g.w-s.w)/2),y+g.top_edge+math.max(0,math.floor((g.header_content-s.h)/2)))
end
function R:chapterMarkers(total,width)
    local c=self.chapter_marker_cache
    if not c or c.total~=total or c.width~=width or c.subchapters~=self.subchapter_ticks then
        c={total=total,width=width,subchapters=self.subchapter_ticks,
            ticks=Layout.chapterTicks(safe(self.ui.toc,"getTocTicks"),total,width,self.subchapter_ticks)}
        self.chapter_marker_cache=c
    end
    return c.ticks
end
function R:statusIcon(key,name,g)
    if not name then return nil end
    local size=math.max(g.px(10),g.font)
    local cache=self.status_images[key]
    if cache and cache.name==name and cache.size==size then return cache.widget end
    if cache then cache.widget:free() end
    local icon=Image:new{file=self.path.."/statusicons/"..name..".svg",width=size,height=size,alpha=true,is_icon=true}
    self.status_images[key]={name=name,size=size,widget=icon}
    return icon
end
function R:wifiState()
    if not self.show_wifi or not Device:hasWifiToggle() then return nil end
    if not Network:getWifiState() then return "wifi_off" end
    return Network:getConnectionState() and "wifi_on" or "wifi_wait"
end
function R:syncState()
    if not self.show_sync or not Sync.find(self.ui) then return nil end
    local state=self.sync_control and self.sync_control:status() or (self.sync_bridge and safe(self.sync_bridge,"state")) or "idle"
    return "sync_"..(state or "idle")
end
function R:statusRefresh()
    if self.status_refresh_pending or self.closed then return end
    self.status_refresh_pending=true
    UI:nextTick(function()
        self.status_refresh_pending=false
        if self.closed or not self.active or self.suspended or Device.screen_saver_mode then return end
        if UI:getTopmostVisibleWidget()==self.ui then
            self:refresh(false)
        else
            -- Let UIManager repaint the reader and any overlapping modal in
            -- stack order; only request a physical refresh of the footer.
            local g=self:geometry()
            UI:setDirty(self.ui,"ui",Geom:new{x=0,y=g.h-g.footer,w=g.w,h=g.footer})
        end
    end)
end
function R:attachSync()
    if not self.sync_bridge then
        self.sync_bridge=Sync.attach(Sync.find(self.ui),function() self:statusRefresh() end)
    end
end
function R:detachSync()
    if self.sync_control then self.sync_control:stop("closed") end
    if self.sync_bridge then self.sync_bridge:close();self.sync_bridge=nil end
end
function R:canEnergySync()
    return self.sync_control and self.sync_control:canEnergy()
end
function R:energySync()
    return self.sync_control and self.sync_control:energyPush()
end
function R:setSyncInterval(minutes)
    self.sync_interval=math.max(0,math.min(120,math.floor(tonumber(minutes) or 0)))
    save("sync_interval",self.sync_interval)
    self.sync_control:baseline()
    self.sync_control:arm()
end
function R:setSyncWifiMode(mode)
    if mode~="temporary" and mode~="leave_on" then mode="online" end
    self.sync_wifi_mode=mode
    save("sync_wifi_mode",mode)
end
function R:onNetworkConnected() self:statusRefresh() end
R.onNetworkDisconnected=R.onNetworkConnected
function R:paintFooter(bb,x,y)
    if not self.active then return end
    local g=self:geometry()
    local top=y+g.h-g.footer
    bb:paintRect(x,top,g.w,g.footer,BB.COLOR_WHITE)
    local data=self:data()
    local labels=Layout.labels(data)
    local rx=x+g.margin;local rw=g.w-2*g.margin
    local ry=top+g.ruler_y
    local line=math.max(1,g.px(.65));local strong=BB.COLOR_BLACK
    bb:paintRect(rx,ry,rw,line,strong)
    -- Real chapter boundaries, not decorative equal intervals. Endpoints
    -- only for books without a usable TOC.
    for _,pos in ipairs{0,rw-1} do
        local ht=g.px(5)
        bb:paintRect(rx+pos,ry-ht,line,ht*2+line,strong)
    end
    for _,tick in ipairs(self:chapterMarkers(data.total,rw)) do
        local ht=g.px(tick.depth==1 and 6 or tick.depth==2 and 4 or 2)
        bb:paintRect(rx+tick.x,ry-ht,line,ht*2+line,strong)
    end
    local marker=math.floor((rw-1)*Layout.progress(data.progress))
    if marker>0 then bb:paintRect(rx,ry-line,marker+1,line*3,BB.COLOR_BLACK) end
    bb:paintRect(rx+marker,ry-g.px(3),math.min(g.px(3),rw-marker),g.px(6)+line,BB.COLOR_BLACK)
    local sync=self:statusIcon("sync",self:syncState(),g)
    local wifi=self:statusIcon("wifi",self:wifiState(),g)
    local gap=g.px(3)
    local sw=sync and sync:getSize().w+gap or 0
    local ww=wifi and wifi:getSize().w+gap or 0
    local left=self:widget("left",labels.left,math.max(1,math.floor(g.w*.32)-sw),g)
    local right=self:widget("right",labels.right,math.max(1,math.floor(g.w*.30)-ww),g)
    local zones=Layout.zones(g,left:getSize().w+sw,right:getSize().w+ww)
    local center=self:widget("center",labels.center,zones.center.w,g)
    local function draw(w,xx)
        local sz=w:getSize()
        local line_h=g.footer_content-g.text_y
        w:paintTo(bb,x+xx,top+g.text_y+math.max(0,math.floor((line_h-sz.h)/2)))
    end
    draw(left,zones.left.x)
    if sync then draw(sync,zones.left.x+left:getSize().w+gap) end
    draw(center,zones.center.x+math.floor((zones.center.w-center:getSize().w)/2))
    local right_x=zones.right.x+zones.right.w-right:getSize().w
    if wifi then draw(wifi,right_x-ww) end
    draw(right,right_x)
end
function R:patch(obj,key,fn)
    local old=obj[key];local raw=rawget(obj,key)
    self.patches[#self.patches+1]={obj=obj,key=key,raw=raw}
    obj[key]=fn(old)
end
function R:restorePatches()
    for i=#self.patches,1,-1 do local p=self.patches[i];p.obj[p.key]=p.raw end
    self.patches={}
end
function R:supported()
    return self.ui and self.ui.document and self.ui.rolling and self.ui.typeset and self.view
        and self.view.view_mode=="page" and self.view.footer and self.view.footer.footer_content
        and self.view.registerViewModule and self.ui.document.setPageMargins
        and self.ui.document.setStatusLineProp
end
function R:reflow()
    if not self.ui or not self.ui.document or not self.ui.typeset then return end
    local m=self.ui.typeset.unscaled_margins
    if m then self.ui.typeset:onSetPageMargins(m) end
    UI:setDirty(self.view.dialog,"partial")
end
function R:refresh(full)
    if not self.active or self.suspended or Device.screen_saver_mode then return end
    if full then UI:setDirty(self.view.dialog,"partial");return end
    local top=UI:getTopmostVisibleWidget()
    if top~=self.ui then return end
    local g=self:geometry()
    UI:widgetRepaint(self.view.footer,0,0)
    UI:setDirty(nil,"ui",Geom:new{x=0,y=g.h-g.footer,w=g.w,h=g.footer})
end
function R:activate()
    if self.active or not self.enabled or not self:supported() then return false end
    local f,d,v=self.view.footer,self.ui.document,self.view
    self.old_visible=v.footer_visible
    self.old_reclaim=f.reclaim_height
    self.old_status=d.configurable and d.configurable.status_line or 1
    self.active=true
    local me=self
    self:patch(d,"setPageMargins",function(old)
        return function(doc,left,top,right,bottom)
            local g=me:geometry()
            -- Stock footer preferences may be adjusted while ReaderX is on.
            -- Guarantee its reserved area even when native overlap was enabled.
            if f.reclaim_height then bottom=bottom+g.footer end
            local topmargin=g.top_gap and g.header+g.top_gap or math.max(top,g.header+g.px(3))
            local bottommargin=g.bottom_gap and g.footer+g.bottom_gap or math.max(bottom,g.footer)
            return old(doc,left,topmargin,right,bottommargin)
        end
    end)
    self:patch(d,"setStatusLineProp",function(old)
        return function(doc,value) me.old_status=value;return old(doc,1) end
    end)
    -- Suppress the native line while the plugin reserves its own top margin.
    -- Use the wrapper deliberately, then restore the desired native setting.
    local status=self.old_status;d:setStatusLineProp(1);self.old_status=status
    self.ui.rolling.cre_top_bar_enabled=false
    f.reclaim_height=false
    v.footer_visible=true
    self:patch(f,"getHeight",function() return function() return me:geometry().footer end end)
    self:patch(f,"applyFooterMode",function(old)
        return function(footer,mode)
            old(footer,mode)
            me.old_visible=v.footer_visible
            v.footer_visible=true
        end
    end)
    self:patch(f,"paintTo",function() return function(_,bb,x,y) me:paintFooter(bb,x,y) end end)
    self:patch(f,"updateFooterText",function()
        return function(_,force,full) if force then me:refresh(full) end end
    end)
    self:patch(f,"TapFooter",function()
        return function(_,ges)
            local g=me:geometry();local p=ges and ges.pos
            if not p or p.y<g.h-g.footer or p.y>=g.h-g.bottom_edge then return false end
            if p.y<=g.h-g.footer+g.text_y then
                local ratio=Layout.progress((p.x-g.margin)/(g.w-2*g.margin))
                me.ui:handleEvent(Event:new("GotoPercent",ratio*100))
            else
                me.ui:handleEvent(Event:new("ShowSkimtoDialog"))
            end
            return true
        end
    end)
    self:patch(f,"onHoldFooter",function()
        return function(_,ges)
            local g=me:geometry();local p=ges and ges.pos
            if not p or p.y<g.h-g.footer or p.y>=g.h-g.bottom_edge then return false end
            me.ui:handleEvent(Event:new("ShowSkimtoDialog"));return true
        end
    end)
    v:registerViewModule("readerx_header",{paintTo=function(_,bb,x,y) me:paintHeader(bb,x,y) end})
    if Device:isTouchDevice() and not self.panel_zones_registered then
        self.ui:registerTouchZones({
            {id="readerx_footer_tap",ges="tap",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
                overrides={"readerfooter_tap","tap_forward","tap_backward","readerconfigmenu_tap","readerconfigmenu_ext_tap"},
                handler=function(ges) if me.active then return f:TapFooter(ges) end return false end},
            {id="readerx_footer_hold",ges="hold",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
                overrides={"readerfooter_hold","readerhighlight_hold"},
                handler=function(ges) if me.active then return f:onHoldFooter(ges) end return false end},
        })
        self.panel_zones_registered=true
    end
    self:reflow()
    self:scheduleClock()
    return true
end
function R:deactivate(reflow)
    if not self.active then return end
    self.active=false
    if self.clock_job then UI:unschedule(self.clock_job) end
    local v,d=self.view,self.ui and self.ui.document
    self:restorePatches()
    if v and v.view_modules then v.view_modules.readerx_header=nil end
    if v and v.footer then
        v.footer.reclaim_height=v.footer.settings.reclaim_height
        v.footer_visible=self.old_visible
        v.footer.visibility_change=nil
    end
    self:freeText()
    if d and reflow then
        local status=d.configurable and d.configurable.status_line or self.old_status or 1
        d:setStatusLineProp(status)
        if self.ui.rolling then self.ui.rolling.cre_top_bar_enabled=status==0 end
        self:reflow()
        if v.footer then
            v.footer:applyFooterMode(v.footer.mode)
            v.footer:onUpdateFooter(false)
        end
    end
end
function R:scheduleClock()
    if not self.clock_job then
        self.clock_job=function()
            if self.active then
                if Device:hasWifiToggle() then pcall(Network.queryNetworkState,Network) end
                self:refresh(false);self:scheduleClock()
            end
        end
    end
    UI:unschedule(self.clock_job)
    if self.active and not self.suspended then UI:scheduleIn(61-tonumber(os.date("%S")),self.clock_job) end
end
function R:sync()
    if self.enabled and self:supported() then
        if not self.active then
            local ok,err=xpcall(function() self:activate() end,debug.traceback)
            if not ok then
                logger.warn("ReaderX activation failed",err)
                pcall(self.deactivate,self,true)
            end
        end
    elseif self.active then self:deactivate(true) end
end
function R:setupExtras()
    if self.extras_ready then return end
    self.extras_ready=true
    local function build(folder)
        local class=dofile(self.path.."/"..folder.."/main.lua")
        return class:new{path=self.path.."/"..folder,ui=self.ui,view=self.view,
            dialog=self.dialog,document=self.ui.document,readerx=self}
    end
    -- Existing plugins may still be installed. Reuse them rather than
    -- installing a second CSS wrapper or a second tap map.
    if self.ui.crossreaderstyles then
        self.styles=self.ui.crossreaderstyles;self.legacy_styles=true
    elseif self.ui.rolling and self.ui.styletweak and self.ui.doc_settings then
        local ok,mod=pcall(build,"styles")
        if ok then self.styles=mod;mod:onReaderReady() else logger.warn("ReaderX styles unavailable",mod) end
    end
    -- Prefer the integrated tap controller even if an old CrossReader
    -- zones plugin remains installed. It shares the saved profile and
    -- the same registration id; the live map is replaced, not duplicated.
    local ok,mod=pcall(build,"zones")
    if ok then self.zones=mod;mod:onReaderReady() else logger.warn("ReaderX zones unavailable",mod) end
    self.ui.menu.tab_item_table=nil
end
function R:onReaderReady()
    self:attachSync()
    self:sync()
    self:setupExtras()
    UI:nextTick(function()
        if not self.closed then
            self:attachSync()
            self.sync_control:baseline()
            self.sync_control:arm()
        end
        if not self.closed and self.zones and not self.legacy_zones then self.zones:ensurePriority() end
    end)
end
function R:onChangeViewMode()
    UI:nextTick(function() if not self.closed then self:sync();if self.zones and not self.legacy_zones then self.zones:ensurePriority() end end end)
end
function R:onSetDimensions()
    if self.active then
        self:freeText()
        UI:nextTick(function() if self.active and not self.closed then self:reflow() end end)
    end
end
function R:onTocReset() self.chapter_data=nil;self.chapter_marker_cache=nil end
function R:onDocumentRerendered() self.chapter_data=nil;self.chapter_marker_cache=nil end
function R:onSuspend()
    self.suspended=true
    self.sync_control:stop("suspend")
    if self.clock_job then UI:unschedule(self.clock_job) end
end
function R:onResume()
    self.suspended=false
    self.sync_control:arm()
    if Device:hasWifiToggle() then pcall(Network.queryNetworkState,Network) end
    if self.active and not Device.screen_saver_mode then self:refresh(false);self:scheduleClock() end
end
function R:onOutOfScreenSaver()
    UI:nextTick(function()
        if self.active and not self.closed and not self.suspended then self:refresh(false);self:scheduleClock() end
    end)
end
function R:onCloseDocument()
    if self.zones and self.zones.close then self.zones:close() end
    self:detachSync()
    if self.styles and not self.legacy_styles then self.styles:onCloseDocument() end
    self:deactivate(false)
end
function R:onCloseWidget() self.closed=true;if self.zones and self.zones.close then self.zones:close() end;self:detachSync();self:deactivate(false);self:freeText() end
function R:setSpacing(key,value)
    self.spacing[key]=Layout.offset(value,nil)
    if self.spacing[key]==nil then
        G_reader_settings:delSetting("readerx_"..key);G_reader_settings:flush()
    else save(key,self.spacing[key]) end
    if self.active then self:reflow() end
end
function R:spacingMenu()
    local items={}
    local function offset(key,label,auto)
        return {text_func=function()
            local v=self.spacing[key]
            return label..": "..(v==nil and auto and l("как в KOReader","native") or tostring(v or 0))
        end,callback=function()
            local w=require("ui/widget/spinwidget"):new{
                title_text=label,value=self.spacing[key] or 0,value_min=0,value_max=48,
                value_step=1,value_hold_step=5,precision="%d",wrap=false,
                info_text=l("Единицы масштабируются по размеру экрана.","Units scale with screen size."),
                callback=function(widget) self:setSpacing(key,widget.value) end,
                ok_always_enabled=true,
            }
            UI:show(w)
        end}
    end
    items[#items+1]=offset("top_edge",l("Отступ верхней строки от края","Header inset from edge"))
    items[#items+1]=offset("bottom_edge",l("Отступ нижней строки от края","Footer inset from edge"))
    items[#items+1]=offset("top_gap",l("От верхней строки до текста","Header to text gap"),true)
    items[#items+1]=offset("bottom_gap",l("От текста до нижней панели","Text to footer gap"),true)
    items[#items+1]={text=l("Сбросить отступы ReaderX","Reset ReaderX spacing"),callback=function()
        self.spacing={}
        for _,k in ipairs{"top_edge","bottom_edge","top_gap","bottom_gap"} do G_reader_settings:delSetting("readerx_"..k) end
        G_reader_settings:flush()
        if self.active then self:reflow() end
    end}
    return items
end
function R:addToMainMenu(items)
    local me=self
    local function size(n,label)
        return {text=label,checked_func=function() return me.scale==n end,
            callback=function()
                me.scale=n;save("scale",n);me:freeText();if me.active then me:reflow() end
            end}
    end
    local menu={
        {text=l("Интерфейс чтения AlReaderX","AlReaderX reading layout"),
            checked_func=function() return me.enabled end,
            callback=function() me.enabled=not me.enabled;save("enabled",me.enabled);me:sync() end},
        {text=l("Размер служебного текста","Status text size"),sub_item_table={
            size(80,l("Мелкий","Small")),size(100,l("Обычный","Normal")),size(130,l("Крупный","Large"))}},
        {text=l("Отступы и поля ReaderX","ReaderX spacing"),sub_item_table=self:spacingMenu()},
        {text=l("Индикатор Wi-Fi","Wi-Fi indicator"),checked_func=function() return me.show_wifi end,
            callback=function() me.show_wifi=not me.show_wifi;save("show_wifi",me.show_wifi);me:refresh(true) end},
        {text=l("Индикатор Deluxe-Sync","Deluxe-Sync indicator"),checked_func=function() return me.show_sync end,
            callback=function() me.show_sync=not me.show_sync;save("show_sync",me.show_sync);me:refresh(true) end},
        {text_func=function()
            return l("Периодическая отправка позиции: ","Periodic progress push: ")..
                (me.sync_interval>0 and tostring(me.sync_interval)..l(" мин"," min") or l("выкл.","off"))
        end,callback=function()
            UI:show(require("ui/widget/spinwidget"):new{
                title_text=l("Интервал отправки позиции","Progress push interval"),
                value=me.sync_interval,value_min=0,value_max=120,value_step=1,value_hold_step=5,
                unit=l("мин","min"),precision="%d",ok_always_enabled=true,
                info_text=l("0 — выключено. Требуется автосинхронизация Deluxe-Sync. Отправка только при изменении позиции. Поведение Wi-Fi задаётся отдельно.",
                    "0 disables. Deluxe-Sync Auto-Sync required. Sends only changed progress. Wi-Fi behavior is configured separately."),
                callback=function(w) me:setSyncInterval(w.value) end,
            })
        end},
        {text=l("Wi-Fi при периодической отправке","Wi-Fi during periodic push"),sub_item_table={
            {text=l("Только при доступной сети","Only when online"),checked_func=function() return me.sync_wifi_mode=="online" end,
                callback=function() me:setSyncWifiMode("online") end},
            {text=l("Тихо включать и выключать","Silently enable and restore"),checked_func=function() return me.sync_wifi_mode=="temporary" end,
                enabled_func=function() return me.sync_control:canQuietWifi() end,
                callback=function() me:setSyncWifiMode("temporary") end},
            {text=l("Тихо включать, оставлять включённым","Silently enable and leave on"),checked_func=function() return me.sync_wifi_mode=="leave_on" end,
                enabled_func=function() return me.sync_control:canQuietWifi() end,
                callback=function() me:setSyncWifiMode("leave_on") end},
            {text=l("Как работает","How it works"),callback=function()
                UI:show(require("ui/widget/infomessage"):new{text=l(
                    "Тихие режимы Kindle используют сохранённые сети без окна поиска. Если Wi-Fi уже включён, ReaderX его не выключает. При ошибке временно включённый Wi-Fi выключается. Состояние обмена — в нижней строке; системные уведомления прошивки не подавляются.",
                    "Kindle silent modes use saved networks without the scan dialog. Already enabled Wi-Fi is not switched off. On failure, temporarily enabled Wi-Fi is restored. Status is shown in the footer; firmware notifications are not suppressed.")})
            end},
        }},
        {text=l("Расшифровка статуса синхронизации","Sync status legend"),callback=function()
            UI:show(require("ui/widget/infomessage"):new{text=l(
                "✓ — текущая позиция отправлена всем включённым серверам.\n↑ — позиция изменилась после отправки.\n↓ — удалённая позиция получена, но не обязательно принята.\nКруговые стрелки — обмен идёт.\nЧасы — запись в очереди.\n! — ошибка.\nПоловина круга — разные результаты серверов.\nПунктирная стрелка — сервер не вернул позицию.\nКруг с чертой — результат неизвестен в этом сеансе.\nСтатус не подтверждает, что другое устройство уже получило позицию.",
                "Check: current position sent to every enabled server.\nUp: local position changed since push.\nDown: remote position fetched, not necessarily accepted.\nCircular arrows: request active.\nClock: queued.\n!: error.\nHalf circle: mixed server results.\nDashed arrow: no remote record.\nDash in circle: no known result this session.\nDoes not confirm delivery to another device.")})
        end},
        {text=l("Отметки подглав на шкале","Subchapter markers on ruler"),
            checked_func=function() return me.subchapter_ticks end,
            callback=function() me.subchapter_ticks=not me.subchapter_ticks;save("subchapter_ticks",me.subchapter_ticks);me.chapter_marker_cache=nil;if me.active then me:refresh(true) end end},
    }
    if self.styles then menu[#menu+1]={text=l("Оформление текста и профили","Text styles and profiles"),callback=function() me.styles:openEditor() end} end
    if self.ui.font and self.ui.typeset and self.ui.rolling then
        menu[#menu+1]={text=l("Точная настройка типографики","Precise typography"),sub_item_table=require("readerxtypography").menu(self)}
    end
    if self.zones then
        menu[#menu+1]={text=l("Зоны касания 3 × 3","3 × 3 tap zones"),callback=function() me.zones:_showEditor() end}
        menu[#menu+1]={text=l("Быстрая панель","Quick actions"),callback=function() me.zones:_quickPanel() end}
        menu[#menu+1]={text=l("Настройка быстрой панели","Edit quick actions"),callback=function() me.zones:_showQuickMenuEditor() end}
    end
    menu[#menu+1]={text=l("О плагине","About"),callback=function()
        UI:show(require("ui/widget/infomessage"):new{text=l("ReaderX 1.0 beta.9\nКолонтитулы, оформление текста, профили, типографика, зоны касания и быстрая панель.\nPDF и непрерывная прокрутка сохраняют штатные колонтитулы.",
            "ReaderX 1.0 beta.9\nReading layout, styles, profiles, typography, tap zones and quick actions.\nPDF and continuous scroll retain native header and footer.")})
    end}
    items.readerx={text="ReaderX",sorting_hint="tools",sub_item_table=menu}
end
return R
