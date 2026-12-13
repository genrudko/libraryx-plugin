-- One non-interactive worker at a time; current page takes priority.
-- Cache files are the only communication with the parent.
local UI=require("ui/uimanager")
local time=require("ui/time")
local FFI=require("ffi/util")
local DataStorage=require("datastorage")
local lfs=require("libs/libkoreader-lfs")
local Cache=require("libraryxcovercache")
local Debug=require("libraryxdebug")
local W={}
local active,pending
local scheduled=false
local metrics={workers=0,cancelled=0,updates=0,fallback=0}
local tick
local function schedule(delay)
    if not scheduled then
        scheduled=true
        UI:scheduleIn(delay or .12,function() scheduled=false;tick() end)
    end
end
local function live(p)
    return p and not p.owner.closed and p.owner.generation==p.generation
end
local function visible(p)
    return live(p) and UI:getTopmostVisibleWidget()==p.owner
end
local function kill()
    if active and not active.stopped then
        active.stopped=true;metrics.cancelled=metrics.cancelled+1
        pcall(FFI.terminateSubProcess,active.pid)
    end
end
local function finish(p)
    if not live(p) then return end
    if p.changed and visible(p) then
        metrics.updates=metrics.updates+1
        UI:setDirty(p.owner,"ui",p.owner.dimen)
    end
    if p.prefetch and not p.is_prefetch then
        UI:scheduleIn(.45,function()
            if visible(p) and not pending and not active then
                local reqs=p.prefetch()
                if reqs and #reqs>0 then W.submit(p.owner,p.generation,reqs,nil,nil,true) end
            end
        end)
    end
end
local function collect(p)
    if not live(p) then return false end
    local missing={}
    for _,entry in ipairs(p.entries) do
        if not entry.done then
            local v=Cache.lookup(entry.req)
            if v then
                entry.done=true
                if p.apply and p.apply(entry,v) then p.changed=true end
            else missing[#missing+1]=entry end
        end
    end
    return missing
end
local function childDir(pid)
    return DataStorage:getDataDir().."/cache/libraryx-cover-worker-"..tostring(pid)
end
local function spawn(p,missing)
    if not Cache.prepare() or not FFI.runInSubProcess then return false end
    -- Do not share an inherited CoverBrowser SQLite connection across fork.
    local manager=package.loaded.bookinfomanager
    if manager and manager.closeDbConnection then
        local ok=pcall(manager.closeDbConnection,manager)
        if not ok then return false end
    end
    local requests,keys={},{}
    for _,entry in ipairs(missing) do
        requests[#requests+1]=entry.req;keys[entry.req.key]=true
    end
    local ok,pid=pcall(FFI.runInSubProcess,function(child)
        -- Same isolation principle as KOReader CoverBrowser: indexing covers
        -- must not replace the live reader's CREngine cache.
        local dir=childDir(child)
        if not lfs.mkdir(dir) then return end
        local cre=require("document/credocument"):engineInit()
        cre.initCache(dir,0,true,G_reader_settings:readSetting("cre_storage_size_factor") or 20)
        for _,req in ipairs(requests) do pcall(Cache.write,req) end
        if manager and manager.closeDbConnection then pcall(manager.closeDbConnection,manager) end
    end)
    if not ok or not pid then return false end
    active={pid=pid,owner=p.owner,keys=keys,start=time.now(),stopped=false,prefetch=p.is_prefetch}
    metrics.workers=metrics.workers+1
    UI:preventStandby()
    return true
end
tick=function()
    if active then
        if time.now()-active.start>time.s(30) then kill() end
        if FFI.isSubProcessDone(active.pid) then
            local done=active;active=nil
            UI:allowStandby()
            -- Own disposable child directory only, never the reader cache.
            pcall(FFI.purgeDir,childDir(done.pid))
            if pending and live(pending) then
                local left=collect(pending)
                if left then
                    -- Do not retry a failed or crashed decoder in the UI process.
                    -- Missing requests from a DIFFERENT page may start a new job.
                    for _,e in ipairs(left) do
                        if done.keys[e.req.key] and not done.stopped then e.done=true end
                    end
                end
            end
        end
    end
    if pending and not live(pending) then pending=nil end
    if pending then
        local p=pending
        local missing=collect(p)
        if #missing==0 then pending=nil;finish(p)
        elseif not active then
            if not spawn(p,missing) then
                -- Fork or cache unavailable: preserve functionality with bounded
                -- deferred in-process work, and keep RAM thumbnails.
                local e=missing[1];e.done=true
                if not p.is_prefetch then
                    metrics.fallback=metrics.fallback+1
                    local ok,v=pcall(Cache.fill,e.req,true)
                    if ok and v and p.apply and p.apply(e,v) then p.changed=true end
                else
                    for _,entry in ipairs(missing) do entry.done=true end
                end
            end
        end
    end
    if active or pending then schedule() end
end
function W.submit(owner,generation,entries,apply,prefetch,is_prefetch)
    if owner.closed or owner.generation~=generation then return end
    if is_prefetch and (pending or active) then return end
    pending={owner=owner,generation=generation,entries=entries,apply=apply,prefetch=prefetch,is_prefetch=is_prefetch}
    if active then
        local overlap=false
        for _,e in ipairs(entries) do if active.keys[e.req.key] then overlap=true;break end end
        if not overlap and #entries>0 then kill() end
    end
    schedule(.03)
end
function W.cancel(owner)
    if pending and (not owner or pending.owner==owner) then pending=nil end
    if active and (not owner or active.owner==owner) then kill();schedule(.03) end
end
function W.stats()
    local t={busy=active~=nil or pending~=nil}
    for k,v in pairs(metrics) do t[k]=v end
    return t
end
return W
