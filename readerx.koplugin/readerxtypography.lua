local UI=require("ui/uimanager")
local Spin=require("ui/widget/spinwidget")
local Event=require("ui/event")
local T={}
local function tr(a,b)
    return tostring(G_reader_settings:readSetting("language","en")):lower():sub(1,2)=="ru" and a or b
end
function T.fields(owner)
    local ui=owner.ui
    if not (ui.font and ui.typeset and ui.rolling and ui.typeset.unscaled_margins) then return {} end
    local function native(label,key,event,lo,hi,unit)
        return {key=key,label=label,value=ui.font.configurable[key],min=lo,max=hi,step=1,unit=unit,
            apply=function(v) ui:handleEvent(Event:new(event,v)) end}
    end
    local function margin(label,i)
        return {key="margin_"..i,label=label,value=ui.typeset.unscaled_margins[i],min=0,max=128,step=1,
            apply=function(v)
                local old=ui.typeset.unscaled_margins
                local m={old[1],old[2],old[3],old[4]};m[i]=v
                local cfg=ui.typeset.configurable
                cfg.h_page_margins={m[1],m[3]};cfg.t_page_margin=m[2];cfg.b_page_margin=m[4]
                ui.typeset.unscaled_margins=m
                ui:handleEvent(Event:new("SetPageMargins",m))
            end}
    end
    return {
        native(tr("Размер шрифта","Font size"),"font_size","SetFontSize",12,255),
        native(tr("Межстрочный интервал","Line spacing"),"line_spacing","SetLineSpace",50,200,"%"),
        margin(tr("Поле текста слева","Text left margin"),1),
        margin(tr("Поле текста сверху","Text top margin"),2),
        margin(tr("Поле текста справа","Text right margin"),3),
        margin(tr("Поле текста снизу","Text bottom margin"),4),
    }
end
function T.menu(owner)
    local items={}
    for _,f in ipairs(T.fields(owner)) do
        items[#items+1]={text_func=function() return f.label..": "..tostring(f.value or "") end,
            callback=function()
                UI:show(Spin:new{title_text=f.label,value=f.value,value_min=f.min,value_max=f.max,
                    value_step=f.step,value_hold_step=f.step*5,precision="%d",unit=f.unit,wrap=false,
                    callback=function(w) f.apply(w.value) end})
            end}
    end
    return items
end
return T
