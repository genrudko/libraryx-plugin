-- Data-only reader for the literal tables written by native KOReader LuaSettings.
-- Do not load/dofile/evaluate archived settings. Reject nonliteral Lua safely.
local M={}
local MAX=32*1024*1024
local function parse(s)
    assert(type(s)=="string" and #s<=MAX,"settings exceed portable restore limit")
    local i,n=1,#s
    local function fail() error("unsupported settings syntax at byte "..i,0) end
    local function longopen()
        local eq=s:match("^%[(=*)%[",i)
        if eq then
            local a,b=s:find("]"..eq.."]",i+#eq+2,true)
            if not a then fail() end
            local value=s:sub(i+#eq+2,a-1)
            i=b+1
            if value:sub(1,2)=="\r\n" then value=value:sub(3)
            elseif value:match("^[\r\n]") then value=value:sub(2) end
            return value
        end
    end
    local function skip()
        while true do
            local _,b=s:find("^%s+",i);if b then i=b+1 end
            if s:sub(i,i+1)~="--" then return end
            i=i+2
            if s:match("^%[=*%[",i) then longopen()
            else i=(s:find("[\r\n]",i) or n+1) end
        end
    end
    local escapes={a="\a",b="\b",f="\f",n="\n",r="\r",t="\t",v="\v",["\\"]="\\",["'"]="'",['"']='"'}
    local function quoted()
        local q=s:sub(i,i);i=i+1
        local out={}
        while i<=n do
            local a,b=s:find("[\\\r\n"..q.."]",i)
            if not a then fail() end
            out[#out+1]=s:sub(i,a-1);i=b+1
            local ch=s:sub(a,a)
            if ch==q then return table.concat(out) end
            if ch~="\\" then fail() end
            ch=s:sub(i,i);i=i+1
            if escapes[ch] then out[#out+1]=escapes[ch]
            elseif ch=="\r" or ch=="\n" then
                if ch=="\r" and s:sub(i,i)=="\n" then i=i+1 end
                out[#out+1]="\n"
            elseif ch=="z" then local _,e=s:find("^%s+",i);if e then i=e+1 end
            elseif ch=="x" then
                local h=s:sub(i,i+1);if not h:match("^%x%x$") then fail() end
                out[#out+1]=string.char(tonumber(h,16));i=i+2
            elseif ch:match("%d") then
                local d=ch..(s:match("^%d?%d?",i) or "")
                i=i+#d-1;local v=tonumber(d);if v>255 then fail() end
                out[#out+1]=string.char(v)
            else fail() end
        end
        fail()
    end
    local function take(c)
        skip();if s:sub(i,i+#c-1)~=c then fail() end;i=i+#c
    end
    local value
    local function tableval(depth)
        if depth>128 then fail() end
        take("{");local t,seen,idx={},{},1
        while true do
            skip();if s:sub(i,i)=="}" then i=i+1;return t end
            local key,v
            local ident=s:match("^([%a_][%w_]*)%s*=",i)
            if s:sub(i,i)=="[" and not s:match("^%[=*%[",i) then
                i=i+1;key=value(depth+1);take("]");take("=");v=value(depth+1)
            elseif ident then
                i=i+#ident;key=ident;take("=");v=value(depth+1)
            else key=idx;idx=idx+1;v=value(depth+1) end
            if key==nil or (type(key)=="number" and key~=key) or seen[key] then fail() end
            seen[key]=true;t[key]=v
            skip();local sep=s:sub(i,i)
            if sep=="," or sep==";" then i=i+1
            elseif sep~="}" then fail() end
        end
    end
    value=function(depth)
        skip();local ch=s:sub(i,i)
        if ch=="{" then return tableval(depth)
        elseif ch=='"' or ch=="'" then return quoted()
        elseif s:match("^%[=*%[",i) then return longopen() end
        local tok=s:match("^([^%s,;{}%[%]=]+)",i)
        if not tok then fail() end
        i=i+#tok
        if tok=="true" then return true elseif tok=="false" then return false elseif tok=="nil" then return nil end
        local num=tonumber(tok)
        if num and num==num and num~=math.huge and num~=-math.huge then return num end
        fail()
    end
    skip();take("return");local t=value(0);skip()
    if s:sub(i,i)==";" then i=i+1;skip() end
    if type(t)~="table" or i<=n then fail() end
    return t
end
M.parse=parse
function M.read(path)
    local f=assert(io.open(path,"rb"));local s=f:read(MAX+1) or "";f:close()
    return parse(s)
end
function M.encode(t) return "return "..require("dump")(t,nil,true).."\n" end
function M.kind(name)
    local p=name:lower():gsub("%.old$","")
    if p=="data/settings.reader.lua" then return "reader"
    elseif p=="data/settings/deluxe-sync/settings.lua" then return "deluxe"
    elseif p=="data/settings/deluxe-sync/queue.lua" then return "queue" end
end
function M.merge(kind,source,local_settings)
    if kind=="reader" then
        source.device_id=local_settings.device_id
        source.readerx_device_name=local_settings.readerx_device_name
        -- Journals and undo state are local to the physical device.
        for _,k in ipairs{"readerx_sync_journal_v1","readerx_mode_previous_v1","readerx_mode_previous_book_v1","readerx_native_slots_v1","readerx_compact_last_v1"} do
            source[k]=local_settings[k]
        end
        if type(source.readerx_modes_v1)=="table" then
            local local_modes={}
            for _,m in ipairs(type(local_settings.readerx_modes_v1)=="table" and local_settings.readerx_modes_v1 or {}) do
                if type(m)=="table" and type(m.name)=="string" then local_modes[m.name]=m end
            end
            for _,m in ipairs(source.readerx_modes_v1) do
                if type(m)=="table" and type(m.profile)=="table" then
                    local own=local_modes[m.name]
                    local p=own and type(own.profile)=="table" and own.profile or {}
                    m.profile.display=p.display;m.profile.energy=p.energy
                    if type(m.profile.controls)=="table" then m.profile.controls.hold=type(p.controls)=="table" and p.controls.hold or nil end
                end
            end
        end
    elseif kind=="deluxe" then
        local src=source.data or {};assert(type(src)=="table","invalid Deluxe settings")
        local dst=local_settings.data or {};assert(type(dst)=="table","invalid local Deluxe settings")
        src.device_id=dst.device_id
        -- Registration has to be renewed for the receiving device.
        for _,server in ipairs(src.servers or {}) do
            if type(server.capabilities)=="table" then server.capabilities.device_registered=nil end
        end
        source.data=src
    else error("unknown identity settings") end
    return source
end
return M
