-- Local display identity: separate from document hashes and server credentials.
-- This module is also copied to the bundled Deluxe-Sync under ReaderXDevice.lua.
local M={KEY="readerx_device_name"}
function M.normalize(value)
    if type(value)~="string" then return nil,"invalid" end
    if value:find("[%z\1-\31\127]") or #value>192 then return nil,"invalid" end
    value=value:match("^%s*(.-)%s*$")
    if value=="" then return nil end
    local i,n=1,0
    while i<=#value do
        local a,b,c,d=value:byte(i,i+3)
        local function cont(x) return x and x>=128 and x<=191 end
        local k
        if a<128 then k=1
        elseif a>=194 and a<=223 and cont(b) then
            if a==194 and b<160 then return nil,"invalid" end
            k=2
        elseif a>=224 and a<=239 and cont(b) and cont(c)
            and not (a==224 and b<160) and not (a==237 and b>=160) then k=3
        elseif a>=240 and a<=244 and cont(b) and cont(c) and cont(d)
            and not (a==240 and b<144) and not (a==244 and b>=144) then k=4
        else return nil,"invalid" end
        i=i+k;n=n+1
        if n>48 then return nil,"invalid" end
    end
    return value
end
function M.get(settings,model)
    local value=settings and settings:readSetting(M.KEY)
    return M.normalize(value) or M.normalize(model) or "KOReader device"
end
function M.set(settings,value)
    local normalized,err=M.normalize(value)
    if err then return false,err end
    if normalized then settings:saveSetting(M.KEY,normalized) else settings:delSetting(M.KEY) end
    settings:flush()
    return true
end
-- Explicit repair for previously cloned Deluxe-Sync IDs. Never called
-- by normal naming, install, startup or restore.
function M.newId()
    local f=assert(io.open("/dev/urandom","rb"))
    local bytes=f:read(16);f:close()
    assert(bytes and #bytes==16,"random device ID unavailable")
    return (bytes:gsub(".",function(c)return string.format("%02x",c:byte()) end))
end
function M.replaceDeluxeId(store,verify)
    local old=store.data.device_id
    local id=M.newId()
    if id==old then return false end
    local flags={}
    for _,server in ipairs(store.data.servers or {}) do
        if type(server.capabilities)=="table" then
            flags[#flags+1]={caps=server.capabilities,value=server.capabilities.device_registered}
            server.capabilities.device_registered=nil
        end
    end
    store.data.device_id=id
    local ok=pcall(function() store:flush();assert(verify(id),"new ID not saved") end)
    if not ok then
        store.data.device_id=old
        for _,f in ipairs(flags) do f.caps.device_registered=f.value end
        pcall(store.flush,store)
        return false
    end
    return true,id
end
return M
