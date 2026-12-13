-- Only a single regular FB2 entry is eligible. No extraction to disk,
-- no alteration of KOReader sidecars or its native checksum.
local M={}
local lfs=require("libs/libkoreader-lfs")
local Archive=require("ffi/archiver")
local sha=require("ffi/sha2")
local ffi=require("ffi")
local lib=ffi.loadlib("archive","13")
local bit=require("bit")
local function partial(r,size)
    local update=sha.md5()
    local pos=0
    local buf=ffi.new("uint8_t[65536]")
    local function read(n,collect)
        local chunks={}
        while n>0 do
            local count=tonumber(lib.archive_read_data(r.archive,buf,math.min(n,65536)))
            assert(count>0,"truncated FB2")
            if collect then chunks[#chunks+1]=ffi.string(buf,count) end
            n=n-count;pos=pos+count
        end
        if collect then return table.concat(chunks) end
    end
    for i=-1,10 do
        local off=bit.lshift(1024,2*i)
        if off>=size then break end
        read(off-pos,false)
        update(read(math.min(1024,size-off),true))
    end
    read(size-pos,false)
    assert(lib.archive_read_data(r.archive,buf,1)==0,"FB2 checksum or size error")
    return update()
end
function M.digest(path)
    if type(path)~="string" or not path:lower():match("%.fb2%.zip$") then return nil end
    local r=Archive.Reader:new()
    local ok,result=pcall(function()
        assert(r:open(path),"cannot open ZIP")
        local entry
        for e in r:iterate() do
            if e.mode=="file" then
                assert(not entry and e.path:lower():match("%.fb2$"),"not a single FB2 ZIP")
                assert(e.size>0 and e.size<=128*1024*1024,"FB2 size limit")
                entry=e
            else assert(e.mode=="directory","unsupported ZIP entry") end
        end
        assert(not r.err and entry,"invalid FB2 ZIP")
        assert(r:seek(entry.index),"cannot seek FB2")
        return partial(r,tonumber(entry.size))
    end)
    r:close()
    if ok then return result end
    return nil,result
end
function M.attach(owner,enabled,notify)
    local old=owner.getDocumentDigest
    local old_apply=owner.applyRemotePosition
    local old_alias=owner.store.getAliases
    -- Compatibility stubs/unsupported versions must not change behavior.
    if type(old)~="function" or type(old_apply)~="function" or type(old_alias)~="function" then return nil end
    local raw,raw_apply,raw_alias=rawget(owner,"getDocumentDigest"),rawget(owner,"applyRemotePosition"),rawget(owner.store,"getAliases")
    local state={owner=owner,enabled=enabled,notify=notify}
    function state:ids()
        local native=old(owner)
        if not self.enabled() then return native,native end
        local path=owner.ui.document and owner.ui.document.file
        if not path or not path:lower():match("%.fb2%.zip$") then return native,native end
        local info=lfs.attributes(path)
        if not info then return native,native end
        local stamp=path.."|"..tostring(info.size).."|"..tostring(info.modification).."|"..tostring(native)
        if self.stamp~=stamp then
            self.stamp=stamp
            self.digest,self.error=M.digest(path)
            if self.error then require("logger").warn("ReaderX FB2 identity:",self.error) end
        end
        return self.digest or native,native
    end
    local digest=function() local id=state:ids();return id end
    local aliases=function(store,canonical)
        local list={}
        for _,a in ipairs(old_alias(store,canonical) or {}) do list[#list+1]=a end
        local normalized,native=state:ids()
        if canonical==normalized and native and native~=normalized then
            for _,a in ipairs(old_alias(store,native) or {}) do list[#list+1]=a end
            for _,server in ipairs(store:getEnabledServers()) do
                if server.checksum_method~="filename" then
                    list[#list+1]={server_id=server.id,remote_document=native}
                end
            end
        end
        return list
    end
    local apply=function(o,group)
        local normalized,native=state:ids()
        if normalized~=native and group and group.progress then
            for _,item in ipairs(group.servers or {}) do
                if item.document==native or item.document==normalized then
                    local doc=o.ui.document
                    local ok,valid=pcall(function() return doc:isXPointerInDocument(group.progress) end)
                    valid=ok and valid==true
                    if valid then
                        o.ui:handleEvent(require("ui/event"):new("GotoXPointer",group.progress))
                    else
                        require("logger").warn("ReaderX rejected invalid FB2 XPointer",group.progress)
                        if state.notify then state.notify(group) end
                    end
                    return
                end
            end
        end
        return old_apply(o,group)
    end
    owner.getDocumentDigest=digest;owner.applyRemotePosition=apply;owner.store.getAliases=aliases
    function state:close()
        if owner.getDocumentDigest==digest then owner.getDocumentDigest=raw end
        if owner.applyRemotePosition==apply then owner.applyRemotePosition=raw_apply end
        if owner.store.getAliases==aliases then owner.store.getAliases=raw_alias end
    end
    return state
end
return M
