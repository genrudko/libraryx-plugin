-- CrossReader portable settings v1. No authentication/secret, file path,
-- screen dimension, local sidecar ID, page number or font files.
-- Import is PREVIEW ONLY. Device-specific actions are deliberately excluded.
local ROOT=assert(debug.getinfo(1,'S').source:match('^@(.+)/settings_capsule%.lua$'))
local Styles=dofile(ROOT..'/style_profiles.lua')
local Library=dofile(ROOT..'/named_library.lua')
local JSON=require('json')
local JUtil=require('json.util')
local SHA=require('ffi/sha2')
local Capsule={}
local MAGIC='CRPREF1\n'
local MAX=65536
local ACTIONS={[0]=true,[1]=true,[2]=true,[5]=true,[16]=true}
local function allowed(t,keys)
    if type(t)~='table' then return false end
    for k in pairs(t) do if not keys[k] then return false end end
    return true
end
local function dense(v,n)
    if type(v)~='table' then return false end
    local count=0
    for k in pairs(v) do
        if type(k)~='number' or k%1~=0 or k<1 or k>n then
            return false
        end
        count=count+1
    end
    return count==n
end
function Capsule.validate(capsule)
    if not allowed(capsule,{
        schema=true,global_style=true,named_styles=true,tap_grid=true
    }) or capsule.schema~=1 then
        return nil,'invalid portable settings capsule'
    end
    if capsule.global_style~=nil and
       Styles.validate(capsule.global_style)~=true then
        return nil,'invalid global visual profile'
    end
    if Library.validate(capsule.named_styles)~=true then
        return nil,'invalid named visual profiles'
    end
    if capsule.tap_grid~=nil then
        local grid=capsule.tap_grid
        if not allowed(grid,{short=true}) or not dense(grid.short,9) then
            return nil,'invalid supported tap mapping'
        end
        for i=1,9 do
            if type(grid.short[i])~='number' or
                not ACTIONS[grid.short[i]] then
                return nil,'unsupported tap zone command'
            end
        end
    end
    return true
end
function Capsule.make(global,named,tap_grid)
    local output={schema=1,named_styles=named or Library.empty(),
        global_style=global,tap_grid=tap_grid}
    local valid,reason=Capsule.validate(output)
    if not valid then return nil,reason end
    return Styles.copy(output)
end
function Capsule.encode(content)
    local valid,reason=Capsule.validate(content)
    if not valid then return nil,reason end
    local cloned=Styles.copy(content)
    cloned.named_styles.profiles=JUtil.InitArray(cloned.named_styles.profiles)
    cloned.tap_grid=cloned.tap_grid and {
        short=JUtil.InitArray(cloned.tap_grid.short)
    } or nil
    local bytes=JSON.encode(cloned)
    if type(bytes)~='string' or #bytes>MAX-100 then
        return nil,'settings payload too large'
    end
    return MAGIC..SHA.sha256(bytes)..'\n'..bytes
end
function Capsule.decode(archive)
    if type(archive)~='string' or #archive>MAX or
       archive:sub(1,#MAGIC)~=MAGIC then
        return nil,'invalid settings archive magic or size'
    end
    local digest,bytes=archive:sub(#MAGIC+1):match('^([0-9a-f]+)\n(.*)$')
    if not digest or #digest~=64 or SHA.sha256(bytes)~=digest then
        return nil,'settings archive SHA-256 mismatch'
    end
    local ok,decoded=pcall(JSON.decode,bytes)
    if not ok then return nil,'malformed settings archive JSON' end
    local valid,reason=Capsule.validate(decoded)
    if not valid then return nil,reason end
    return decoded
end
return Capsule
