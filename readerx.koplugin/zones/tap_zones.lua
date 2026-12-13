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

-- Source parity: row (1, 4, 7) based on y, then columns based on x.
function M.zone(x, y, width, height)
    if not (valid_dimension(width) and valid_dimension(height)) then return nil end
    if not (type(x) == "number" and type(y) == "number") then return nil end
    if x ~= x or y ~= y or x < 0 or y < 0 or x >= width or y >= height then return nil end
    local result = y > height / 3 and 4 or 1
    if y > height * 2 / 3 then result = result + 3 end
    if x > width / 3 then result = result + 1 end
    if x > width * 2 / 3 then result = result + 1 end
    return result
end

local function action(raw_id)
    if type(raw_id) ~= "number" or raw_id ~= math.floor(raw_id) then return nil end
    local result = M.COMMAND[raw_id]
    if result == "none" then return nil end
    return result
end

-- Does not consume events in UI chrome or when modal focus is active.
-- Bars must be dispatched by their own, higher-priority controllers.
function M.resolve(profile, x, y, width, height, kind, modal_active)
    if modal_active then return nil end
    local zone = M.zone(x, y, width, height)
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
