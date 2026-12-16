-- Promote only the fallback (sorting_hint) entry produced by KOReader's
-- MenuSorter. Explicit placements and disabled entries from user order
-- remain authoritative. Do not edit the cached global order or settings.
local M={}
function M.prioritize(tabs)
    for _,tab in ipairs(tabs or {}) do
        if tab.id=="tools" then
            for i,item in ipairs(tab) do
                if item.id=="readerx" and item.new==true and item.sorting_hint=="tools" then
                    if i>1 then table.insert(tab,1,table.remove(tab,i)) end
                    return
                end
            end
            return
        end
    end
end
-- KOReader v2026.07's sorter consumes its flat input and decorates
-- the root items in place. Preserve only the pre-build seed, not the
-- generated plugin entries or a previously sorted tree.
local function copy(t,seen)
    if type(t)~="table" then return t end
    seen=seen or {}
    if seen[t] then return seen[t] end
    local out={}
    seen[t]=out
    for k,v in pairs(t) do out[k]=copy(v,seen) end
    return setmetatable(out,getmetatable(t))
end
local function hasSeed(items)
    return type(items)=="table" and type(items["KOMenu:menu_buttons"])=="table"
end
function M.attach(menu)
    local original=menu and menu.setUpdateItemTable
    if type(original)~="function" then return end
    local raw=rawget(menu,"setUpdateItemTable")
    local seed=hasSeed(menu.menu_items) and copy(menu.menu_items) or nil
    local wrapper=function(self,...)
        if hasSeed(self.menu_items) then
            seed=copy(self.menu_items)
        elseif seed then
            -- A genuine cache invalidation needs a fresh flat input.
            -- Native registered widgets will provide their current entries.
            self.menu_items=copy(seed)
        end
        local result=original(self,...)
        M.prioritize(self.tab_item_table)
        return result
    end
    menu.setUpdateItemTable=wrapper
    return function()
        if menu.setUpdateItemTable==wrapper then menu.setUpdateItemTable=raw end
    end
end
return M
