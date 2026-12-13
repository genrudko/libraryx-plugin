-- CrossReader named visual styles; portable independent of device DPI.
-- Named snapshots are immutable unless user explicitly selects overwrite.
local ROOT=assert(debug.getinfo(1,'S').source:match('^@(.+)/named_library%.lua$'))
local Styles=dofile(ROOT..'/style_profiles.lua')
local Library={}
local LIMIT=32
local function clone(x)return Styles.copy(x)end
-- Pure UTF-8 validation, independent of KOReader's native ffi initialization.
-- Reject truncated/overlong sequences, surrogates and codepoints beyond U+10FFFF.
local function utf8_length(s)
    local i,count=1,0
    while i<=#s do
        local a=s:byte(i)
        local n,minimum,cp
        if a<=0x7f then n=1;minimum=0;cp=a
        elseif a>=0xc2 and a<=0xdf then n=2;minimum=0x80;cp=a%32
        elseif a>=0xe0 and a<=0xef then n=3;minimum=0x800;cp=a%16
        elseif a>=0xf0 and a<=0xf4 then n=4;minimum=0x10000;cp=a%8
        else return nil end
        if i+n-1>#s then return nil end
        for j=1,n-1 do
            local b=s:byte(i+j)
            if b<0x80 or b>0xbf then return nil end
            cp=cp*64+(b%64)
        end
        if cp<minimum or cp>0x10ffff or
            (cp>=0xd800 and cp<=0xdfff) then return nil end
        count=count+1;i=i+n
    end
    return count
end
local function valid_name(name)
    if type(name)~='string' or #name<1 or #name>120 or
       name:find('[%z\1-\31\127/\\<>]') or name:match('^%s') or
       name:match('%s$') then return false end
    local length=utf8_length(name)
    return length~=nil and length<=48
end
Library.valid_name=valid_name
local function has_only(obj,allowed)
    if type(obj)~='table' then return false end
    for k in pairs(obj) do if not allowed[k] then return false end end
    return true
end
local function dense(list)
    if type(list)~='table' then return false end
    local n,highest=0,0
    for k in pairs(list) do
        if type(k)~='number' or k<1 or k%1~=0 then return false end
        n=n+1;highest=math.max(highest,k)
    end
    return n==highest and n<=LIMIT
end
local function validate(set)
    if not has_only(set,{schema=true,profiles=true}) or set.schema~=1 or
       not dense(set.profiles) then
        return nil,'invalid named style library'
    end
    local seen={}
    for _,item in ipairs(set.profiles) do
        if not has_only(item,{name=true,profile=true}) or
           not valid_name(item.name) or
           Styles.validate(item.profile)~=true then
            return nil,'invalid style entry'
        end
        if seen[item.name] then return nil,'duplicate named style' end
        seen[item.name]=true
    end
    return true
end
Library.validate=validate
function Library.empty()return {schema=1,profiles={}}end
function Library.load(raw)
    if raw==nil then return Library.empty() end
    local valid,err=validate(raw)
    if not valid then return nil,err end
    return clone(raw)
end
function Library.names(raw)
    local ok,err=validate(raw)
    if not ok then return nil,err end
    local names={}
    for _,entry in ipairs(raw.profiles) do names[#names+1]=entry.name end
    table.sort(names)
    return names
end
function Library.find(raw,name)
    local ok,err=validate(raw)
    if not ok then return nil,err end
    if not valid_name(name) then return nil,'invalid style name' end
    for _,entry in ipairs(raw.profiles) do
        if entry.name==name then return clone(entry.profile) end
    end
    return nil,'unknown named profile'
end
function Library.save(raw,name,profile,overwrite)
    local ok,err=validate(raw)
    if not ok then return nil,err end
    if not valid_name(name) or Styles.validate(profile)~=true then
        return nil,'invalid profile name or styling'
    end
    local output=clone(raw)
    local existing
    for i,item in ipairs(output.profiles) do
        if item.name==name then existing=i;break end
    end
    if existing and not overwrite then
        return nil,'profile already exists; confirmation required'
    end
    if not existing and #output.profiles>=LIMIT then
        return nil,'maximum named style profiles reached'
    end
    if existing then
        output.profiles[existing].profile=clone(profile)
    else
        output.profiles[#output.profiles+1]={name=name,profile=clone(profile)}
    end
    table.sort(output.profiles,function(a,b)return a.name<b.name end)
    return output
end
function Library.remove(raw,name)
    local ok,err=validate(raw)
    if not ok then return nil,err end
    local output=clone(raw)
    for i,item in ipairs(output.profiles) do
        if item.name==name then
            table.remove(output.profiles,i)
            return output
        end
    end
    return nil,'named profile not found'
end
local function deep_equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not deep_equal(v,b[k]) then return false end end
    for k,v in pairs(b) do if a[k]==nil and v~=nil then return false end end
    return true
end
function Library.merge(local_set,remote_set,choices)
    local ok,why=validate(local_set)
    if not ok then return nil,why end
    ok,why=validate(remote_set)
    if not ok then return nil,why end
    if choices~=nil and type(choices)~='table' then
        return nil,'invalid named profile choices'
    end
    choices=choices or {}
    local current=clone(local_set)
    local by_name={}
    for _,entry in ipairs(current.profiles) do
        by_name[entry.name]=entry.profile
    end
    local conflicts,unknown={},{}
    local added,identical,overwritten,kept=0,0,0,0
    for _,entry in ipairs(remote_set.profiles) do
        local prior=by_name[entry.name]
        if prior==nil then
            if choices[entry.name]~=nil then
                return nil,'choice for nonconflicting profile'
            end
            local updated,why=Library.save(current,entry.name,entry.profile)
            if not updated then return nil,why end
            current=updated
            by_name[entry.name]=clone(entry.profile)
            added=added+1
        elseif deep_equal(prior,entry.profile) then
            if choices[entry.name]~=nil then
                return nil,'choice for identical profile'
            end
            identical=identical+1
        else
            local choice=choices[entry.name]
            if choice~=nil and choice~='keep' and choice~='incoming' then
                return nil,'unsupported conflict decision'
            end
            conflicts[#conflicts+1]={
                name=entry.name,local_profile=clone(prior),
                incoming_profile=clone(entry.profile),resolved=choice~=nil,
            }
            if choice=='incoming' then
                local updated,why=Library.save(current,entry.name,
                    entry.profile,true)
                if not updated then return nil,why end
                current=updated
                by_name[entry.name]=clone(entry.profile)
                overwritten=overwritten+1
            elseif choice=='keep' then
                kept=kept+1
            else
                unknown[#unknown+1]=entry.name
            end
        end
    end
    local incoming={}
    for _,entry in ipairs(remote_set.profiles) do incoming[entry.name]=true end
    for name in pairs(choices) do
        if not incoming[name] then return nil,'unknown import profile choice' end
    end
    table.sort(conflicts,function(a,b)return a.name<b.name end)
    return {updated=current,conflicts=conflicts,
        unresolved=#unknown,added=added,identical=identical,
        overwritten=overwritten,kept=kept}
end
return Library
