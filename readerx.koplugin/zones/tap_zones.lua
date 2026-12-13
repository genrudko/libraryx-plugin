-- CrossReader: standalone, platform-independent tap-zone decision layer.
-- AlReaderX 1.33 getTapZone computes three rows x three columns;
-- boundary comparisons use >, not >=. Coordinates are zero-based.
local M = {}

M.COMMAND = {
    [0] = "none",
    [1] = "next_page",
    [2] = "previous_page",
    [5] = "main_menu",
    [16] = "quick_panel",
    -- Local reader features only. Never add network/device actions here.
    [17] = "table_of_contents",
    [18] = "bookmarks",
    [19] = "reading_settings",
    [20] = "book_status",
    [21] = "visual_styles",
    [22] = "library",
    [23] = "previous_chapter",
    [24] = "next_chapter",
    [25] = "history_back",
    [26] = "history_forward",
    [27] = "bookmark_toggle",
    [28] = "bookmark_previous",
    [29] = "bookmark_next",
    [30] = "text_search",
    [31] = "go_to_page",
    [42] = "sync_read_position",
    [43] = "sync_write_position",
    [64] = "system_brightness_dialog",
}

M.ALREADER_REFERENCE = {
    short = { 2, 16, 1, 2, 16, 1, 1, 5, 1 },
    long  = { 0, 0, 42, 0, 0, 0, 0, 0, 0 },
    header = 43,
    status = 64,
}

local function valid_dimension(value)
    return type(value) == "number" and value == value and value > 0 and value < math.huge
end

-- Four independent edge sizes in percent. Keep a usable center strip.
-- The exact one-third default preserves the original boundary rule.
M.DEFAULT_SIZES={left=100/3,right=100/3,top=100/3,bottom=100/3}
M.MIN_EDGE=5
M.MIN_CENTER=10
M.OPPOSITE={left="right",right="left",top="bottom",bottom="top"}
function M.normalizeSizes(s)
    s=type(s)=="table" and s or {}
    local r={}
    for k,d in pairs(M.DEFAULT_SIZES) do
        local v=s[k]
        r[k]=type(v)=="number" and v==v and v>=M.MIN_EDGE and v<=100-M.MIN_EDGE-M.MIN_CENTER and v or d
    end
    for _,pair in ipairs{{"left","right"},{"top","bottom"}} do
        local a,b=pair[1],pair[2]
        if r[a]+r[b]>100-M.MIN_CENTER then
            r[a],r[b]=M.DEFAULT_SIZES[a],M.DEFAULT_SIZES[b]
        end
    end
    return r
end
function M.setSize(s,key,value)
    local opposite=M.OPPOSITE[key]
    if not opposite or type(value)~="number" or value~=value then return nil end
    local r=M.normalizeSizes(s)
    if value<M.MIN_EDGE or value>100-M.MIN_CENTER-r[opposite] then return nil end
    r[key]=value
    return r
end
function M.boundaries(w,h,s)
    local r=M.normalizeSizes(s)
    -- Avoid floating-point drift at the historical exact thirds.
    local function first(n,v)
        return v==100/3 and n/3 or n*v/100
    end
    local function last(n,v)
        return v==100/3 and n*2/3 or n*(100-v)/100
    end
    return {0,first(w,r.left),last(w,r.right),w},
           {0,first(h,r.top),last(h,r.bottom),h}
end
function M.zone(x,y,width,height,sizes)
    if not (valid_dimension(width) and valid_dimension(height)) then return nil end
    if not (type(x)=="number" and type(y)=="number") then return nil end
    if x~=x or y~=y or x<0 or y<0 or x>=width or y>=height then return nil end
    local xs,ys=M.boundaries(width,height,sizes)
    local col=x>xs[3] and 3 or x>xs[2] and 2 or 1
    local row=y>ys[3] and 3 or y>ys[2] and 2 or 1
    return (row-1)*3+col
end

local function action(raw_id)
    if type(raw_id) ~= "number" or raw_id ~= math.floor(raw_id) then return nil end
    local result = M.COMMAND[raw_id]
    if result == "none" then return nil end
    return result
end

-- Does not consume events in UI chrome or when modal focus is active.
-- Bars must be dispatched by their own, higher-priority controllers.
function M.resolve(profile, x, y, width, height, kind, modal_active, sizes)
    if modal_active then return nil end
    local zone = M.zone(x, y, width, height, sizes)
    if not zone or type(profile) ~= "table" then return nil end
    local entries = (kind == "long") and profile.long or (kind == "short" and profile.short or nil)
    if type(entries) ~= "table" then return nil end
    local id = entries[zone]
    local a = action(id)
    if not a then return nil end
    return { action = a, zone = zone, source_id = id }
end

function M.bar_action(profile, bar, modal_active)
    if modal_active or type(profile) ~= "table" then return nil end
    if bar ~= "header" and bar ~= "status" then return nil end
    return action(profile[bar])
end

return M
