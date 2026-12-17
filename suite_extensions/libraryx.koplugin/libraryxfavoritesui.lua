-- Same category picker and fullscreen LibraryX shell as book favorites.
local F=require("libraryxfavorites")
local L=require("libraryxi18n").t
local M={}
local function info(msg)
    require("ui/uimanager"):show(require("ui/widget/infomessage"):new{text=msg})
end
local function label(kind,key,scope)
    local prefix=kind=="author" and L("favorite_author") or kind=="folder" and L("favorite_folder") or L("favorite_series")
    local name=key
    if kind=="author_series" then name=name.." · "..(scope~="" and scope or L("unknown_author")) end
    return prefix..": "..name
end
function M.open(ui,entry)
    local kind,key,scope=entry.kind,entry.key,entry.scope or ""
    if kind=="folder" then return ui:showFolder(key) end
    if kind=="series" then return ui:openSeries(key,L("series").." / "..key) end
    local name=kind=="author" and key or scope
    local author=name=="" and {id=0,name=L("unknown_author")} or ui:findAuthorByName(name)
    if not author then return info(L("favorite_group_unavailable")) end
    if kind=="author" then return ui:showAuthor(author) end
    return ui:showAuthorSeries(author,key)
end
function M.rows(ui,slug)
    local out={}
    for _,entry in ipairs(F.list(ui.repo,slug)) do
        local e=entry
        local title=label(e.kind,e.key,e.scope)
        out[#out+1]={
            text=title,sort_name=e.key,libraryx_outline="folder",
            libraryx_search_text=title.." "..e.scope,libraryx_favorite_entity=e,
            callback=function() M.open(ui,e) end,
            hold_callback=function() M.actions(ui,e.kind,e.key,e.scope) end,
        }
    end
    return ui:sortCatalogRows(out,false)
end
function M.refresh(ui)
    local UI=require("ui/uimanager")
    for _,view in ipairs(ui.menus or {}) do
        local groups=view.libraryx_favorite_rows
        if groups and not view.closed and UI:isWidgetShown(view) then
            local fresh=M.rows(ui,view.nav_route.slug)
            -- Reuse the same group array used by the normal book sort callback.
            for i=#groups,1,-1 do groups[i]=nil end
            for _,r in ipairs(fresh) do groups[#groups+1]=r end
            local items={}
            for _,r in ipairs(groups) do items[#items+1]=r end
            for _,r in ipairs(view.full_item_table or {}) do
                if not r.libraryx_favorite_entity then items[#items+1]=r end
            end
            view:replaceItems(items)
        end
    end
end
function M.edit(ui,kind,key,scope)
    scope=scope or ""
    if not F.valid(kind,key,scope) then return info(L("favorite_group_unsupported")) end
    local function rows()
        local result={}
        local members=F.memberships(ui.repo,kind,key,scope)
        for _,spec in ipairs(ui.repo:listFavoriteCollections()) do
            local slug=spec.slug
            result[#result+1]={text=ui:favoriteName(spec),checked=members[slug]==true,keep_open=true,action=function()
                local now=F.memberships(ui.repo,kind,key,scope)
                local ok=ui:guardedAction("favorite entity",function()
                    F.set(ui.repo,kind,key,scope,slug,not now[slug])
                    M.refresh(ui)
                end)
                return ok
            end}
        end
        return result
    end
    return require("libraryxchoices").show(L("favorites").." / "..label(kind,key,scope),nil,{factory=rows})
end
function M.actions(ui,kind,key,scope)
    if not F.valid(kind,key,scope or "") then return info(L("favorite_group_unsupported")) end
    return require("libraryxpopup").showRows({
        {outline="favorite",text=L("favorites"),callback=function() M.edit(ui,kind,key,scope) end}
    },nil,nil,{centered=true,width_units=330})
end
return M
