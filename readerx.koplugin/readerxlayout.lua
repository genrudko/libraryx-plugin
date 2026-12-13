-- Geometry in physical pixels, proportional to the shorter screen side.
local M={}
function M.make(w,h,scale)
    local unit=math.min(w,h)/600
    local function px(n) return math.max(1,math.floor(n*unit+.5)) end
    local font=px(12.5*(scale or 100)/100)
    local head=math.max(px(18),font+px(5))
    local foot=math.max(px(33),font+px(20))
    return {w=w,h=h,px=px,font=font,header=head,footer=foot,
        margin=px(8),ruler_y=px(9),ruler_tick=px(4),text_y=px(16)}
end
function M.zones(g,left_w,right_w)
    local gap=g.px(7)
    local left=math.min(left_w,math.floor(g.w*.32))
    local right=math.min(right_w,math.floor(g.w*.30))
    local center_left=g.margin+left+gap
    local center_right=g.w-g.margin-right-gap
    -- Keep chapter centered on the screen when it fits; do not overlap
    -- the other zones on a narrow device or at larger font sizes.
    local half=math.max(1,math.min(g.w/2-center_left,center_right-g.w/2))
    return {left={x=g.margin,w=left},center={x=math.floor(g.w/2-half),w=math.floor(2*half)},
        right={x=g.w-g.margin-right,w=right}}
end
function M.progress(p)
    p=tonumber(p) or 0
    if p~=p then p=0 end
    return math.max(0,math.min(1,p))
end
function M.labels(data)
    local function clean(v) return tostring(v or ""):gsub("[\r\n]+"," "):gsub("^%s+",""):gsub("%s+$","") end
    local title,author=clean(data.title),clean(data.author)
    local header=title~="" and author~="" and title.." • "..author or title~="" and title or author
    local left=string.format("%05.2f%%",M.progress(data.progress)*100)
    if data.decimal_comma then left=left:gsub("%.",",") end
    if data.page and data.total then left=left.."   "..data.page.."/"..data.total end
    local center=clean(data.chapter)
    if center~="" and data.chapter_page and data.chapter_total then
        center="["..data.chapter_page.."/"..data.chapter_total.."] "..center
    end
    local right=data.battery and tostring(data.battery).."%" or ""
    if data.clock and data.clock~="" then right=right~="" and right.."   "..data.clock or data.clock end
    return {header=header,left=left,center=center,right=right}
end
return M
