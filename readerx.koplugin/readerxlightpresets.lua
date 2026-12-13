-- Extend the stock frontlight dialog for the lifetime of the reader.
-- No KOReader file or class mutation. The native controls remain intact.
local Device=require("device")
local UI=require("ui/uimanager")
local Native=require("ui/widget/frontlightwidget")
local Button=require("ui/widget/button")
local H=require("ui/widget/horizontalgroup")
local HS=require("ui/widget/horizontalspan")
local VS=require("ui/widget/verticalspan")
local Text=require("ui/widget/textwidget")
local Font=require("ui/font")
local Spin=require("ui/widget/spinwidget")
local Dialog=require("ui/widget/buttondialog")
local logger=require("logger")
local M={}
local KEY="readerx_light_presets"
local function tr(ru,en)
    return tostring(G_reader_settings:readSetting("language","en")):lower():sub(1,2)=="ru" and ru or en
end
local function clamp(v,lo,hi,default)
    v=tonumber(v)
    if not v or v~=v or v==math.huge or v==-math.huge then v=default end
    return math.max(lo,math.min(hi,math.floor(v+.5)))
end
local function load(panel)
    local raw=G_reader_settings:readSetting(KEY)
    local out={}
    for i=1,3 do
        local r=type(raw)=="table" and type(raw[i])=="table" and raw[i] or {}
        local lo,hi=panel.fl.min,panel.fl.max
        local a=clamp(r.brightness,lo,hi,lo+(hi-lo)*({.8,.4,.15})[i])
        local b
        if panel.has_nl then
            local min,max=panel.nl.min,panel.nl.max
            b=clamp(r.warmth,min,max,min+(max-min)*({.05,.45,.85})[i])
        end
        out[i]={brightness=a,warmth=b}
    end
    return out
end
function M.store(panel,i,brightness,warmth)
    local r=panel.rx_presets[i]
    r.brightness=clamp(brightness,panel.fl.min,panel.fl.max,r.brightness)
    if panel.has_nl then r.warmth=clamp(warmth,panel.nl.min,panel.nl.max,r.warmth) end
    G_reader_settings:saveSetting(KEY,panel.rx_presets);G_reader_settings:flush()
    panel.rx_buttons[i]:setText(M.label(panel,i),panel.rx_buttons[i].width)
    panel:update()
end
function M.label(panel,i)
    local p=panel.rx_presets[i]
    return tostring(i).." · "..p.brightness..(panel.has_nl and "/"..p.warmth or "")
end
function M.apply(panel,i)
    local p=panel.rx_presets[i]
    local power=panel.powerd
    -- Native setBrightness(0) toggles, not sets. Preset zero must be idempotent.
    if p.brightness==panel.fl.min then
        if power:isFrontlightOn() then power:turnOffFrontlight() end
    else
        power:setIntensity(p.brightness)
        if power:isFrontlightOff() then power:turnOnFrontlight() end
    end
    if panel.has_nl then panel:setWarmth(p.warmth,true) end
    power:updateResumeFrontlightState()
    panel.fl.cur=power:frontlightIntensity()
    panel:updateBrightnessWidgets()
    panel:update()
end
function M.edit(panel,i)
    local d
    local p=panel.rx_presets[i]
    local function number(warmth)
        local field=warmth and "warmth" or "brightness"
        local range=warmth and panel.nl or panel.fl
        UI:show(Spin:new{title_text=warmth and tr("Теплота пресета","Preset warmth") or tr("Яркость пресета","Preset brightness"),
            value=p[field],value_min=range.min,value_max=range.max,value_step=1,value_hold_step=5,
            precision="%d",ok_always_enabled=true,callback=function(w)
                M.store(panel,i,warmth and p.brightness or w.value,warmth and w.value or p.warmth)
                if UI:isWidgetShown(d) then UI:close(d) end
                M.edit(panel,i)
            end})
    end
    local buttons={
        {{text=tr("Сохранить текущие значения","Save current values"),callback=function()
            M.store(panel,i,panel.powerd:frontlightIntensity(),panel.has_nl and panel.powerd:toNativeWarmth(panel.powerd:frontlightWarmth()))
            UI:close(d)
        end}},
        {{text=tr("Яркость: ","Brightness: ")..p.brightness,callback=function() number(false) end}},
    }
    if panel.has_nl then buttons[#buttons+1]={{text=tr("Теплота: ","Warmth: ")..p.warmth,callback=function() number(true) end}} end
    buttons[#buttons+1]={{text=tr("Назад","Back"),callback=function() UI:close(d) end}}
    d=Dialog:new{title=tr("Пресет ","Preset ")..i,buttons=buttons}
    UI:show(d)
end
function M.extend(panel)
    -- Native layout: frame -> vertical group -> center -> inner frame
    -- -> main center -> vertical group. Guard against upstream changes.
    local outer=panel.frame and panel.frame[1]
    local center=outer and outer[2]
    local inner=center and center[1]
    local main=inner and inner[1]
    local group=main and main[1]
    assert(group and group.resetLayout and outer.resetLayout and main.dimen and center.dimen,"unknown frontlight layout")
    panel.rx_presets=load(panel);panel.rx_buttons={}
    local spacing=math.max(2,math.floor(panel.span/2))
    local width=math.floor((panel.inner_width-2*spacing)/3)
    local row=H:new{align="center"}
    for i=1,3 do
        local b=Button:new{text=M.label(panel,i),width=width,show_parent=panel,
            callback=function() M.apply(panel,i) end,hold_callback=function() M.edit(panel,i) end}
        panel.rx_buttons[i]=b
        if i>1 then row[#row+1]=HS:new{width=spacing} end
        row[#row+1]=b
    end
    local heading=Text:new{text=tr("Пресеты · удержание — настройка","Presets · hold to edit"),face=Font:getFace("cfont",16),max_width=panel.inner_width,bold=true}
    local added={VS:new{width=spacing},heading,VS:new{width=spacing},row,VS:new{width=spacing}}
    local oldn=#group
    local function resize()
        group:resetLayout();main.dimen.h=group:getSize().h
        center.dimen.h=inner:getSize().h;outer:resetLayout()
    end
    for _,v in ipairs(added) do group[#group+1]=v end
    resize()
    if panel.frame:getSize().h>panel.screen_height then
        -- Compact landscape: omit the extra heading and use available
        -- vertical gaps from the original panel. Preserve every control.
        table.remove(group,oldn+2);heading:free()
        local remaining=panel.frame:getSize().h-panel.screen_height
        local spans={}
        for _,w in ipairs(group) do if getmetatable(w)==VS or w.getSize==VS.getSize then
            if type(w.width)=="number" and w.width>2 then spans[w]=w.width end
        end end
        if remaining>0 then
            for w in pairs(spans) do w.width=2 end
        end
        resize()
    end
    if panel.frame:getSize().h>panel.screen_height then
        -- Native panel may itself be too tall on very small screens.
        -- Never install inaccessible controls: use the native fallback.
        error("extended frontlight panel does not fit")
    end
    panel.layout[#panel.layout+1]=panel.rx_buttons
end
function M.attach()
    if not Device:hasFrontlight() or Device:isAndroid() then return nil end
    local raw=rawget(Device,"showLightDialog")
    local original=Device.showLightDialog
    local Extended=Native:extend{}
    function Extended:layout()
        Native.layout(self)
        M.extend(self)
    end
    local wrap=function(dev,...)
        local ok,p=pcall(Extended.new,Extended,{})
        if ok then UI:show(p) else logger.warn("ReaderX frontlight presets:",p);return original(dev,...) end
    end
    Device.showLightDialog=wrap
    return {close=function()
        if Device.showLightDialog==wrap then Device.showLightDialog=raw end
    end}
end
return M
