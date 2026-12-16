local M={}
M.defaults={ruler_tap="progress",status_tap="skim",ruler_hold="light",status_hold="light"}
M.actions={"progress","skim","light","quick","menu","settings","none"}
function M.valid(k,v)
    if not M.defaults[k] then return false end
    for _,a in ipairs(M.actions) do if v==a then return true end end
    return false
end
function M.load(get)
    local out={}
    for k,v in pairs(M.defaults) do local a=get("footer_"..k,v);out[k]=M.valid(k,a) and a or v end
    return out
end
function M.resolve(actions,gesture,g,p)
    if not p or p.y<g.h-g.footer or p.y>=g.h-g.bottom_edge then return end
    if gesture~="tap" and gesture~="hold" then return end
    if g.ruler_visible==false and g.status_visible==false then return end
    local ruler=g.status_visible==false or (g.ruler_visible~=false and p.y<=g.h-g.footer+g.text_y)
    return actions[(ruler and "ruler_" or "status_")..gesture]
end
return M
