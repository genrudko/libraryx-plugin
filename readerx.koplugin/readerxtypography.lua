local UI=require("ui/uimanager")
local Spin=require("ui/widget/spinwidget")
local Event=require("ui/event")
local T={}
local function tr(a,b)
    return tostring(G_reader_settings:readSetting("language","en")):lower():sub(1,2)=="ru" and a or b
end
local function picker(title,value,minimum,maximum,step,apply,unit)
    UI:show(Spin:new{title_text=title,value=value,value_min=minimum,value_max=maximum,
        value_step=step,value_hold_step=step*5,precision="%d",unit=unit,wrap=false,
        callback=function(w) apply(w.value) end})
end
function T.menu(owner)
    local ui=owner.ui
    local function native(label,key,event,lo,hi,unit)
        return {text_func=function() return label..": "..tostring(ui.font.configurable[key] or "") end,
            callback=function()
                picker(label,ui.font.configurable[key],lo,hi,1,function(v)
                    ui:handleEvent(Event:new(event,v))
                end,unit)
            end}
    end
    local function margin(label,i)
        return {text_func=function() return label..": "..tostring(ui.typeset.unscaled_margins[i]) end,
            callback=function()
                picker(label,ui.typeset.unscaled_margins[i],0,128,1,function(v)
                    local old=ui.typeset.unscaled_margins
                    local m={old[1],old[2],old[3],old[4]};m[i]=v
                    local cfg=ui.typeset.configurable
                    cfg.h_page_margins={m[1],m[3]};cfg.t_page_margin=m[2];cfg.b_page_margin=m[4]
                    ui.typeset.unscaled_margins=m
                    ui:handleEvent(Event:new("SetPageMargins",m))
                end)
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
return T
