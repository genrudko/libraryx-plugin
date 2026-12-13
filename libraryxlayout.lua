-- E-Ink reference: actual AlReaderX 1.33 Android UI at 600x800,
-- with the Android status bar excluded (KOReader owns the whole framebuffer).
-- Preserve complete rows on E-Ink, not Android's partially visible last row.
local M={}
local function clamp(n,a,b) return math.max(a,math.min(b,n)) end
function M.make(w,h,kind,mode,density,scale,root)
    local unit=math.min(w,h)/600
    local function px(n) return math.max(1,math.floor(n*unit+.5)) end
    local margin=px(6)
    local bar=math.min(px(70),math.floor(h/5))
    local gap=px(5)
    local footer_y=h-margin-bar
    local panel_bottom=footer_y-gap
    local top=margin+bar+px(3)
    local bottom=panel_bottom-px(3)
    local rail=px(74)
    local rail_x=w-margin-rail
    local track_x=rail_x-px(5)
    local content_x=margin+px(5)
    local content_w=track_x-content_x-px(2)
    local available=math.max(1,bottom-top)
    local booklike=kind=="books" or kind=="mixed"
    local base=booklike and (mode=="tile" and 215 or mode=="simple" and 80 or 126) or (kind=="choice" and 60 or mode=="tile" and 190 or 80)
    local cols=kind~="choice" and mode=="tile" and math.max(2,math.floor(content_w/px(165))) or 1
    local rows=math.max(1,math.floor((available+px(4))/px(base)))
    if booklike and mode~="tile" and tonumber(density) then
        rows=clamp(math.floor(tonumber(density)),3,10)
    end
    rows=math.max(1,math.min(rows,math.floor(available/px(32))))
    local step=math.min(px(base),math.floor(available/rows))
    if booklike and mode~="tile" and tonumber(density) then
        step=math.floor(available/rows)
    end
    return {w=w,h=h,px=px,unit=unit,margin=margin,rail=rail,rail_x=rail_x,track_x=track_x,
        bar=bar,footer_y=footer_y,panel_bottom=panel_bottom,top=top,bottom=bottom,
        rows=rows,cols=cols,capacity=rows*cols,row_h=step,content_x=content_x,
        content_w=content_w,font_scale=(scale or 100)/100}
end
function M.page(count,capacity,requested)
    local pages=math.max(1,math.ceil(count/capacity))
    local n=tonumber(requested) or 1
    if n~=n then n=1 end
    local p=clamp(math.floor(n),1,pages)
    return p,pages,(p-1)*capacity+1,math.min(count,p*capacity)
end
function M.item(g,slot)
    local row=math.floor((slot-1)/g.cols)
    local col=(slot-1)%g.cols
    local cell=math.floor(g.content_w/g.cols)
    return {x=g.content_x+col*cell,y=g.top+row*g.row_h,w=cell,h=g.row_h}
end
function M.hit(rect,x,y)
    return x>=rect.x and y>=rect.y and x<rect.x+rect.w and y<rect.y+rect.h
end
return M
