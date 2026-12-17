local M={}
local B=require("readerxbackup")
local K="readerx_compact_"
local function get(k,d) return G_reader_settings:readSetting(K..k,d) end
function M.options()
    local interval=tonumber(get("days",0)) or 0
    if interval~=1 and interval~=7 and interval~=30 then interval=0 end
    return {before=get("before",true)~=false,days=interval,keep=math.max(1,math.min(10,math.floor(tonumber(get("keep",3)) or 3))),last=tonumber(get("last_v1",0)) or 0}
end
function M.set(k,v)
    if k=="before" then v=v==true
    elseif k=="days" then assert(v==0 or v==1 or v==7 or v==30)
    elseif k=="keep" then assert(type(v)=="number" and v%1==0 and v>=1 and v<=10)
    else return false end
    G_reader_settings:saveSetting(K..k,v);G_reader_settings:flush();return true
end
function M.create(r,progress)
    if r.closed or r.compact_running then return false,"busy" end
    if r.styles and r.styles.preview_active then return false,"style preview" end
    if r.sync_bridge and r.sync_bridge:isBusy() then return false,"sync busy" end
    r.compact_running=true
    local ok,path,n,size=pcall(function()
        r.ui:saveSettings()
        G_reader_settings:flush()
        local roots=B.roots(r.ui.libraryx)
        local file,count,bytes=B.create(roots,true,progress)
        G_reader_settings:saveSetting(K.."last_v1",os.time());G_reader_settings:flush()
        pcall(B.pruneCompact,roots,M.options().keep,file)
        return file,count,bytes
    end)
    r.compact_running=false
    r.compact_error=not ok
    return ok,path,n,size
end
function M.maybe(r,now)
    now=now or os.time()
    local o=M.options()
    if o.days==0 or r.closed or r.suspended or r.compact_running or now-o.last<o.days*86400 then return false end
    if r.compact_attempt and now-r.compact_attempt<3600 then return false end
    if r.styles and r.styles.preview_active or r.sync_bridge and r.sync_bridge:isBusy() then return false end
    r.compact_attempt=now
    return M.create(r)
end
local function call(o,k,...)
    if not o or type(o[k])~="function" then return nil end
    local ok,v=pcall(o[k],o,...);return ok and v or nil
end
local function installedVersion(path)
    local f=io.open(path,"rb");if not f then return "unknown" end
    local s=f:read(16384);f:close()
    return s and s:match('version%s*=%s*["\']([%w%.%-]+)["\']') or "unknown"
end
function M.diagnostic(r)
    local D=require("device")
    local U=require("readerxupdater")
    local root=r.path:match("^(.*)/[^/]+/?$") or "plugins"
    local status=r.sync_bridge and call(r.sync_bridge,"state")
    local allowed={idle=true,dirty=true,sent=true,received=true,busy=true,error=true,empty=true,queued=true,["partial"]=true}
    local model=tostring(D.model or "unknown"):match("^[%w%._ %-]+$") or "unknown"
    local rev=tostring(call(require("version"),"getCurrentRevision") or "unknown"):match("^[%w%.%-_]+$") or "unknown"
    local report="none"
    local ok,paths=pcall(U.paths,r.path)
    if ok then local good,value=pcall(U.report,paths);if good and type(value)=="string" then report=value:match("^OK") and "OK" or value:match("^ERROR") and "ERROR" or "unknown" end end
    local android=r.android_bridge~=nil
    local authorized=false
    if android then
        local good,value=pcall(r.android_bridge.bridgeStatus)
        authorized=good and type(value)=="table" and value.authorized==true
    end
    return {schema=1,readerx=U.VERSION,koreader=rev,libraryx=installedVersion(root.."/libraryx.koplugin/_meta.lua"),deluxe_sync=installedVersion(root.."/deluxe-sync.koplugin/_meta.lua"),
        model=model,kindle=D:isKindle()==true,android=D:isAndroid()==true,wifi_toggle=call(D,"hasWifiToggle")==true,
        frontlight=call(D,"hasFrontlight")==true,natural_light=call(D,"hasNaturalLight")==true,
        readerx_active=r.active==true,onyx_rotation=r.onyx_rotation~=nil,bridge_available=android,bridge_authorized=authorized,
        sync_state=allowed[status] and status or "unknown",last_update=report,compact_backup_error=r.compact_error==true,
        backup_before_update=M.options().before,backup_interval_days=M.options().days}
end
function M.export(r)
    local roots=B.roots(r.ui.libraryx);local dir=B.folder(roots)
    local path=dir.."/diagnostics-"..require("readerxdevice").newId()..".json"
    local lfs=require("libs/libkoreader-lfs")
    assert(not lfs.symlinkattributes(path) and not lfs.symlinkattributes(path..".part"),"report collision")
    local f=assert(io.open(path..".part","wb"))
    local ok=f:write(require("json").encode(M.diagnostic(r)),"\n");local closed=f:close()
    if not ok or not closed then os.remove(path..".part");error("report write failed") end
    local ffi=require("ffi");pcall(ffi.C.chmod,path..".part",384)
    if not os.rename(path..".part",path) then os.remove(path..".part");error("report rename failed") end
    return path
end
return M
