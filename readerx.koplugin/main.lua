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
local Bars=require("readerxbars")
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
    self.footer_actions=require("readerxfooteractions").load(setting)
    if Device:isAndroid() then self.android_bridge=require("readerxandroid") end
    self.onyx_system_rotation=setting("onyx_system_rotation",true)~=false
    if self.android_bridge and self.android_bridge.isOnyx() then
        self.onyx_rotation=require("readerxrotation").new(self.android_bridge,UI,function(ok,reason)
            if self.closed then return end
            if ok then
                UI:setDirty(self.view and self.view.dialog or self.ui,"full")
            else
                logger.warn("ReaderX Onyx rotation:",reason)
                UI:show(require("ui/widget/infomessage"):new{
                    text=l("Onyx не подтвердил поворот экрана. Можно отключить системный поворот Onyx в настройках ReaderX.",
                        "Onyx did not confirm screen rotation. You can disable Onyx system rotation in ReaderX settings."),timeout=4})
            end
        end)
    end
    self.show_wifi=setting("show_wifi",true)
    self.show_sync=setting("show_sync",true)
    local interval=tonumber(setting("sync_interval",0)) or 0
    self.sync_interval=interval==interval and math.max(0,math.min(120,math.floor(interval))) or 0
    self.fb2_compat=setting("fb2_compat",false)==true
    self.energy_sync_mode=setting("energy_sync_mode","normal")=="quiet" and "quiet" or "normal"
    self.sync_wifi_mode=setting("sync_wifi_mode","online")
    if self.android_bridge then self.sync_wifi_mode="online" end
    if self.sync_wifi_mode~="temporary" and self.sync_wifi_mode~="leave_on" then self.sync_wifi_mode="online" end
    self.sync_control=SyncControl.new{reader=self,device=Device,network=Network,ui=UI,
        android=self.android_bridge,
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
        notify=function(ok,success,total,reason,direction)
            local msg
            if reason=="manual_off" then
                local Confirm=require("ui/widget/confirmbox")
                -- Native pull results are shown on the next tick: do not
                -- replace the result/selection screen with Android Settings.
                UI:nextTick(function()
                    if self.closed then return end
                    UI:show(Confirm:new{text=l("Обмен завершён. Открыть панель для выключения Wi-Fi?","Exchange complete. Open the panel to turn Wi-Fi off?"),
                        ok_text=l("Выключить Wi-Fi","Turn Wi-Fi off"),cancel_text=l("Оставить включённым","Leave on"),
                        ok_callback=function() self.android_bridge.openWifi() end})
                end)
                return
            end
            if direction=="pull" then msg=l("Не удалось получить позицию.","Could not receive progress.")
            elseif ok then msg=l("Позиция отправлена. Wi-Fi выключается.","Position sent. Turning Wi-Fi off.")
            elseif reason=="network" then msg=l("Не удалось подключиться к сети. Позиция не отправлена.","Connection failed. Position not sent.")
            else msg=l("Отправка не подтверждена: ","Push not confirmed: ")..tostring(success).."/"..tostring(total) end
            UI:show(require("ui/widget/infomessage"):new{text=msg,timeout=4})
        end}
    local bars=setting("bars_v1")
    self.bars=type(bars)=="table" and Bars.normalize(bars) or nil
    self.enabled=setting("enabled",true)
    self.scale=tonumber(setting("scale",100)) or 100
    self.scale=math.max(80,math.min(130,self.scale))
    self.subchapter_ticks=setting("subchapter_ticks",true)
    self.spacing={}
    for _,k in ipairs{"top_edge","bottom_edge","top_gap","bottom_gap"} do
        self.spacing[k]=Layout.offset(setting(k,nil),nil)
    end
    if self.ui and self.ui.menu then
        local menu=self.ui.menu
        menu:registerToMainMenu(self)
        self.detach_menu_priority=require("readerxmenu").attach(menu)
        menu.tab_item_table=nil
    end
end
function R:geometry()
    return Bars.geometry(Layout.make(Screen:getWidth(),Screen:getHeight(),self.scale,self.spacing),self.bars)
end
function R:setBars(config)
    self.bars=config and Bars.normalize(config) or nil
    if self.bars then save("bars_v1",self.bars)
    else G_reader_settings:delSetting("readerx_bars_v1");G_reader_settings:flush() end
    self:freeText()
    if self.active then self:reflow();self:refresh(true) end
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
        author=props.authors,series=props.series,progress=p/math.max(1,total),
        page=p,total=total,chapter=chapter.title,chapter_page=chapter.current,
        chapter_total=chapter.count,battery=battery,
        clock=os.date("%H:%M"),decimal_comma=ru()}
end
function R:paintHeader(bb,x,y)
    if not self.active then return end
    local g=self:geometry()
    if g.header<=0 then return end
    if self.bars then
        local corner=g.px(24)
        bb:paintRect(x+corner,y,g.w-2*corner,g.header,BB.COLOR_WHITE)
        Bars.render(self,bb,x,y+g.top_edge,g,"upper",self:data())
        return
    end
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
    if self.android_bridge then
        -- Native NetworkMgr caches its own actions, not the helper's
        -- independent radio transitions. Never use that cache to draw
        -- Android's Wi-Fi icon when actual OS state is available.
        local bridge=self.android_bridge.bridgeStatus()
        if bridge and bridge.authorized and bridge.state_known then
            if not bridge.enabled then return "wifi_off" end
            return self.android_bridge.wifiConnected() and "wifi_on" or "wifi_wait"
        end
        if self.android_bridge.wifiConnected() then return "wifi_on" end
        local enabled=self.android_bridge.wifiEnabled()
        if enabled~=nil then return enabled and "wifi_wait" or "wifi_off" end
    end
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
        if self.settings_controller and not self.closed then self.settings_controller:refreshSync() end
        if self.closed or not self.active or self.suspended or Device.screen_saver_mode then return end
        if UI:getTopmostVisibleWidget()==self.ui then
            self:refresh(false)
        else
            -- Let UIManager repaint the reader and any overlapping modal in
            -- stack order; only request a physical refresh of the footer.
            local g=self:geometry()
            if g.footer>0 then UI:setDirty(self.ui,"ui",Geom:new{x=0,y=g.h-g.footer,w=g.w,h=g.footer}) end
            if self.bars and self.bars.header and g.header>0 then UI:setDirty(self.ui,"ui",Geom:new{x=0,y=0,w=g.w,h=g.header}) end
        end
    end)
end
function R:attachSync()
    if not self.sync_bridge then
        local owner=Sync.find(self.ui)
        self.sync_bridge=Sync.attach(owner,function() self:statusRefresh() end,{onResult=function(token,state,status,body)
            if self.sync_journal then self.sync_journal:result(token,state,status,body) end
        end})
        if self.sync_bridge then
            self.sync_identity=require("readerxidentity").attach(owner,function() return self.fb2_compat end,function()
                self.sync_bridge.identity_error=true;self:statusRefresh()
            end)
            self.sync_journal=require("readerxsyncjournal").attach(owner)
        end
    end
end
function R:detachSync()
    if self.sync_journal then self.sync_journal:close();self.sync_journal=nil end
    if self.sync_control then self.sync_control:stop("closed") end
    if self.sync_bridge then self.sync_bridge:close();self.sync_bridge=nil end
    if self.sync_identity then self.sync_identity:close();self.sync_identity=nil end
end
function R:canEnergySync()
    return self.sync_control and self.sync_control:canEnergy() and (self.android_bridge~=nil or self.energy_sync_mode~="quiet" or self.sync_control:canQuietWifi())
end
function R:energySync(direction)
    if not self:canEnergySync() then return false end
    if self.android_bridge then return self.sync_control:androidEnergy(direction) end
    return self.sync_control:energyPush(self.energy_sync_mode=="quiet" and "manual_quiet" or nil,direction)
end
function R:setSyncInterval(minutes)
    self.sync_interval=math.max(0,math.min(120,math.floor(tonumber(minutes) or 0)))
    save("sync_interval",self.sync_interval)
    self.sync_control:baseline()
    self.sync_control:arm()
end
function R:setFB2Compat(enabled)
    if self.sync_bridge and self.sync_bridge:isBusy() then return false end
    self.fb2_compat=enabled==true;save("fb2_compat",self.fb2_compat)
    if self.sync_bridge then self.sync_bridge.sent={};self.sync_bridge.last={};self.sync_bridge.identity_error=nil end
    if self.sync_control then self.sync_control:baseline() end
    self:statusRefresh()
    return true
end
function R:setEnergySyncMode(mode)
    self.energy_sync_mode=mode=="quiet" and "quiet" or "normal"
    save("energy_sync_mode",self.energy_sync_mode)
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
    if g.footer<=0 then return end
    local top=y+g.h-g.footer
    bb:paintRect(x,top,g.w,g.footer,BB.COLOR_WHITE)
    local data=self:data()
    local labels=Layout.labels(data)
    local rx=x+g.margin;local rw=g.w-2*g.margin
    local ry=top+g.ruler_y
    local line=math.max(1,g.px(.65));local strong=BB.COLOR_BLACK
    if g.ruler_visible~=false then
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
    end
    if g.status_visible==false then return end
    if self.bars then Bars.render(self,bb,x,top+g.text_y,g,"lower",data);return end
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
    if self.bars and self.bars.header then UI:setDirty(self.ui,"ui",Geom:new{x=0,y=0,w=g.w,h=g.header}) end
    if g.footer<=0 then return end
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
            local topmargin=g.header==0 and top or (g.top_gap and g.header+g.top_gap or math.max(top,g.header+g.px(3)))
            local bottommargin=g.footer==0 and bottom or (g.bottom_gap and g.footer+g.bottom_gap or math.max(bottom,g.footer))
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
        return function(_,ges) return me:footerGesture("tap",ges) end
    end)
    self:patch(f,"onHoldFooter",function()
        return function(_,ges) return me:footerGesture("hold",ges) end
    end)
    v:registerViewModule("readerx_header",{paintTo=function(_,bb,x,y) me:paintHeader(bb,x,y) end})
    if Device:isTouchDevice() and not self.panel_zones_registered then
        self.ui:registerTouchZones({
            {id="readerx_footer_tap",ges="tap",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
                overrides={"readerfooter_tap","tap_forward","tap_backward","readerconfigmenu_tap","readerconfigmenu_ext_tap"},
                handler=function(ges) if me.active then return f:TapFooter(ges) end return false end},
            {id="readerx_footer_hold",ges="hold",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
                overrides={"readerfooter_hold","readerhighlight_hold","hold_bottom_left_corner","hold_bottom_right_corner"},
                handler=function(ges) if me.active then return f:onHoldFooter(ges) end return false end},
            {id="readerx_footer_hold_pan",ges="hold_pan",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
                overrides={"readerhighlight_hold_pan"},handler=function() return me.active and me.footer_hold_consumed==true end},
            {id="readerx_footer_hold_release",ges="hold_release",screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
                overrides={"readerhighlight_hold_release"},handler=function()
                    return me:finishFooterHold()
                end},
        })
        self.panel_zones_registered=true
    end
    self:reflow()
    self:scheduleClock()
    return true
end
function R:deactivate(reflow)
    if not self.active then return end
    self.active=false;self.footer_hold_consumed=false;self.footer_hold_light=nil
    self:stopAndroidWifiWatch()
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
                require("readerxmaintenance").maybe(self)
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
    if Device:hasFrontlight() and not self.light_presets then self.light_presets=require("readerxlightpresets").attach() end
    UI:nextTick(function()
        if not self.closed then
            self:attachSync()
            self.sync_control:baseline()
            self.sync_control:arm()
            require("readerxmaintenance").maybe(self)
        end
        if not self.closed and self.zones and not self.legacy_zones then self.zones:ensurePriority() end
    end)
end
function R:onChangeViewMode()
    UI:nextTick(function() if not self.closed then self:sync();if self.zones and not self.legacy_zones then self.zones:ensurePriority() end end end)
end
function R:onSetDimensions()
    if self.settings_controller and self.settings_controller.view then
        UI:nextTick(function()
            if not self.closed and self.settings_controller then self.settings_controller:refresh() end
        end)
    end
    if self.active then
        self:freeText()
        UI:nextTick(function() if self.active and not self.closed then self:reflow() end end)
    end
end
function R:onTocReset() self.chapter_data=nil;self.chapter_marker_cache=nil end
function R:onDocumentRerendered() self.chapter_data=nil;self.chapter_marker_cache=nil end
function R:onSuspend()
    self.suspended=true
    self.footer_hold_consumed=false;self.footer_hold_light=nil
    self:stopAndroidWifiWatch()
    local a=self.sync_control.android_session
    if not (a and a.phase=="connect") then self.sync_control:stop("suspend")
    else
        self.sync_control:stopTimer()
        if a.poll then UI:unschedule(a.poll);a.poll=nil end
    end
    if self.clock_job then UI:unschedule(self.clock_job) end
end
function R:onResume()
    self.suspended=false
    UI:nextTick(function() if not self.closed then require("readerxmaintenance").maybe(self) end end)
    self.sync_control:arm()
    if self.android_bridge then self.sync_control:resumeAndroid();self:watchAndroidWifi() end
    if Device:hasWifiToggle() then pcall(Network.queryNetworkState,Network) end
    if self.active and not Device.screen_saver_mode then self:refresh(false);self:scheduleClock() end
end
function R:onOutOfScreenSaver()
    UI:nextTick(function()
        if self.active and not self.closed and not self.suspended then self:refresh(false);self:scheduleClock() end
    end)
end
function R:onCloseDocument()
    if self.detach_menu_priority then self.detach_menu_priority();self.detach_menu_priority=nil end
    if self.onyx_rotation then self.onyx_rotation:cancel() end
    if self.light_presets then self.light_presets:close();self.light_presets=nil end
    if self.settings_controller then self.settings_controller:forceClose() end
    if self.zones and self.zones.close then self.zones:close() end
    self:detachSync()
    if self.styles and not self.legacy_styles then self.styles:onCloseDocument() end
    self:deactivate(false)
end
function R:onCloseWidget() self.closed=true;if self.detach_menu_priority then self.detach_menu_priority();self.detach_menu_priority=nil end;if self.onyx_rotation then self.onyx_rotation:cancel() end;if self.light_presets then self.light_presets:close();self.light_presets=nil end;if self.settings_controller then self.settings_controller:forceClose() end;if self.zones and self.zones.close then self.zones:close() end;self:detachSync();self:deactivate(false);self:freeText() end
function R:rotate180()
    if self.onyx_rotation and self.onyx_system_rotation then return self.onyx_rotation:start() end
    self.ui:handleEvent(Event:new("InvertRotation"))
    return true
end
function R:setOnyxSystemRotation(enabled)
    if self.onyx_rotation then self.onyx_rotation:cancel() end
    self.onyx_system_rotation=enabled==true
    save("onyx_system_rotation",self.onyx_system_rotation)
end
function R:showLightDialog()
    if self.android_bridge then
        local ok=self.android_bridge.showLight()
        if ok then return true end
    end
    if Device:hasFrontlight() then self.ui:handleEvent(Event:new("ShowFlDialog"));return true end
    return false
end
-- Bounded monitoring after a manual or energy-saving radio transition.
-- Android may take considerably longer than three seconds to associate.
-- No permanent polling, no radio wake, no synthetic network events.
function R:stopAndroidWifiWatch()
    if self.android_wifi_watch then UI:unschedule(self.android_wifi_watch);self.android_wifi_watch=nil end
end
function R:watchAndroidWifi()
    if not self.android_bridge or self.closed or self.suspended then return end
    self:stopAndroidWifiWatch()
    local delays={.25,.75,1,2,4,8,12}
    local i=0
    local function step()
        if self.closed or self.suspended or not self.active then self:stopAndroidWifiWatch();return end
        pcall(Network.queryNetworkState,Network)
        self:statusRefresh()
        i=i+1
        if delays[i] then UI:scheduleIn(delays[i],step) else self.android_wifi_watch=nil end
    end
    self.android_wifi_watch=step
    step()
end
function R:toggleWifi()
    if self.android_bridge then
        local state=self.android_bridge.wifiEnabled()
        if state==nil then state=self.android_bridge.wifiConnected() end
        local desired=not state
        if not self.android_bridge.setWifi(desired) then self.android_bridge.openWifi()
        end
        self:watchAndroidWifi()
        return true
    end
    self.ui:handleEvent(Event:new("ToggleWifi"));return true
end
function R:setFooterAction(key,value)
    local F=require("readerxfooteractions")
    if F.valid(key,value) then self.footer_actions[key]=value;save("footer_"..key,value) end
end
function R:footerGesture(gesture,ges)
    local F=require("readerxfooteractions")
    local g=self:geometry();local p=ges and ges.pos
    if gesture=="tap" then self.footer_hold_consumed=false;self.footer_hold_light=nil end
    if gesture=="hold" then self.footer_hold_light=nil end
    local action=F.resolve(self.footer_actions,gesture,g,p)
    if not action then if gesture=="hold" then self.footer_hold_consumed=false end;return false end
    if gesture=="hold" then self.footer_hold_consumed=true end
    if action=="progress" then
        local ratio=Layout.progress((p.x-g.margin)/(g.w-2*g.margin))
        self.ui:handleEvent(Event:new("GotoPercent",ratio*100))
    elseif action=="light" then
        if gesture=="hold" and self.android_bridge then
            -- Do not let the finger-up land on the newly opened system
            -- window. Capture the hold now and invoke after hold_release.
            self.footer_hold_light=true
        else self:showLightDialog() end
    elseif action=="quick" then if self.zones then self.zones:_dispatch("quick_panel",p) end
    elseif action=="menu" then self.ui.menu:onPressMenu()
    elseif action=="settings" then self:openSettings("footer_actions")
    elseif action=="skim" then self.ui:handleEvent(Event:new("ShowSkimtoDialog"))
    end
    return true
end
function R:finishFooterHold()
    local used=self.footer_hold_consumed
    local light=self.footer_hold_light
    self.footer_hold_consumed=false;self.footer_hold_light=nil
    if not self.active or not used then return false end
    if light then UI:nextTick(function()
        if self.active and not self.closed and not self.suspended then self:showLightDialog() end
    end) end
    return true
end
function R:setSpacing(key,value)
    self.spacing[key]=Layout.offset(value,nil)
    if self.spacing[key]==nil then
        G_reader_settings:delSetting("readerx_"..key);G_reader_settings:flush()
    else save(key,self.spacing[key]) end
    if self.active then self:reflow() end
end
function R:openSettings(route)
    if not self.settings_controller then self.settings_controller=require("readerxsettings").new(self) end
    return self.settings_controller:open(route)
end
function R:addToMainMenu(items)
    local me=self
    items.readerx={text=l("Настройки ReaderX","ReaderX settings"),sorting_hint="tools",
        keep_menu_open=true,callback=function() me:openSettings() end}
end
return R
