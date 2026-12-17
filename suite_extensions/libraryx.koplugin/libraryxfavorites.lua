-- Independent favorite memberships for catalog entities. The key is the
-- catalog's own stable name/path, never a transient author or book row ID.
-- Keep book_collections and folder bookmarks unchanged.
local M={}
local kinds={author=true,series=true,author_series=true,folder=true}
local slugs={to_read=true,read=true,later=true,worthy=true,trash=true,unknown=true}
local function text(x,empty)
    return type(x)=="string" and #x<=4096 and (empty or #x>0) and not x:find("[%z%c]")
end
function M.valid(kind,key,scope)
    if not kinds[kind] or not text(key) or not text(scope or "",true) then return false end
    if kind~="author_series" and scope and scope~="" then return false end
    if kind=="folder" then
        if key:sub(1,1)~="/" or (key~="/" and key:sub(-1)=="/") or key:find("//",1,true) then return false end
        for part in key:gmatch("[^/]+") do
            if part=="." or part==".." or part==".libraryx-remote" or part==".libraryx-remote-auth" then return false end
        end
    end
    return true
end
function M.schema(db)
    db:exec([[
        CREATE TABLE IF NOT EXISTS lx_favorite_entities (
            kind TEXT NOT NULL CHECK(kind IN ('author','series','author_series','folder')),
            entity_key TEXT NOT NULL CHECK(length(entity_key)>0),
            scope TEXT NOT NULL DEFAULT '',
            slug TEXT NOT NULL CHECK(slug IN ('to_read','read','later','worthy','trash','unknown')),
            PRIMARY KEY(kind,entity_key,scope,slug)
        );
        CREATE INDEX IF NOT EXISTS idx_lx_favorite_entities_slug ON lx_favorite_entities(slug,kind,entity_key,scope);
    ]])
end
local function rows(repo,sql,...)
    local stmt=repo.storage:open():prepare(sql)
    stmt:reset():bind(...)
    local out={}
    local ok,err=pcall(function()
        while true do local row=stmt:step();if not row then break end;out[#out+1]=row end
    end)
    stmt:close()
    if not ok then error(err,0) end
    return out
end
function M.memberships(repo,kind,key,scope)
    scope=scope or ""
    assert(M.valid(kind,key,scope),"invalid favorite entity")
    local found={}
    for _,r in ipairs(rows(repo,"SELECT slug FROM lx_favorite_entities WHERE kind=? AND entity_key=? AND scope=?;",kind,key,scope)) do
        found[r[1]]=true
    end
    return found
end
function M.set(repo,kind,key,scope,slug,enabled)
    scope=scope or ""
    assert(M.valid(kind,key,scope) and slugs[slug],"invalid favorite membership")
    if enabled then
        rows(repo,"INSERT OR IGNORE INTO lx_favorite_entities(kind,entity_key,scope,slug) VALUES(?,?,?,?);",kind,key,scope,slug)
    else
        rows(repo,"DELETE FROM lx_favorite_entities WHERE kind=? AND entity_key=? AND scope=? AND slug=?;",kind,key,scope,slug)
    end
end
function M.list(repo,slug)
    assert(not slug or slugs[slug],"unknown favorite collection")
    local result
    if slug then
        result=rows(repo,"SELECT kind,entity_key,scope FROM lx_favorite_entities WHERE slug=? ORDER BY kind,entity_key,scope;",slug)
    else
        result=rows(repo,"SELECT DISTINCT kind,entity_key,scope FROM lx_favorite_entities ORDER BY kind,entity_key,scope;")
    end
    local out={}
    for _,r in ipairs(result) do
        if M.valid(r[1],r[2],r[3]) then out[#out+1]={kind=r[1],key=r[2],scope=r[3]} end
    end
    return out
end
return M
