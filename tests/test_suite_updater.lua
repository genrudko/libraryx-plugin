local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"))
package.path=root.."/readerx.koplugin/?.lua;"..package.path
local U=require("readerxupdater")
local lfs=require("libs/libkoreader-lfs")
local json=require("json")
local sha=require("ffi/sha2")
local dir=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
local function read(p) local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
local function write(p,s) local f=assert(io.open(p,"wb"));assert(f:write(s));assert(f:close()) end
local function mk(p) assert(lfs.mkdir(p)) end
local names={"readerx.koplugin","libraryx.koplugin","deluxe-sync.koplugin"}
mk(dir.."/plugins")
for _,p in ipairs(names) do mk(dir.."/plugins/"..p);write(dir.."/plugins/"..p.."/main.lua","return {}");write(dir.."/plugins/"..p.."/old-marker","old "..p) end
write(dir.."/settings.reader.lua","keep all settings")
local paths=U.paths(dir.."/plugins/readerx.koplugin")
local m=json.decode(read(root.."/artifacts/suite-update.json"))
local data=read(root.."/artifacts/"..m.file)
assert(m.sha256==sha.sha256(data) and m.size==#data)
assert(U.newer("1.0.0-beta.14","1.0.0-beta.9") and U.newer("1.0.0","1.0.0-beta.14"))
assert(not U.newer("1.0.0-beta.9","1.0.0-beta.14") and not U.newer("1.0.0-beta.14","1.0.0-beta.14"))
assert(not pcall(U.validate,{schema=1,version=m.version,file="../bad.zip",size=m.size,sha256=m.sha256}))
assert(U.check(function(url,sink) assert(url:match("suite%-update%.json$"));sink(json.encode(m));sink(nil) end).version==m.version)
U.VERSION="1.0.0-beta.13"
local function fetch(url,sink)
 assert(url:sub(-#m.file)==m.file)
 for i=1,#data,16384 do sink(data:sub(i,i+16383)) end;sink(nil)
end
assert(not pcall(U.prepare,paths,m,function(_,sink)sink(data:sub(1,-2))end))
assert(not pcall(U.prepare,paths,m,function(_,sink)sink("x"..data:sub(2))end))
local plan=U.prepare(paths,m,fetch)
assert(read(dir.."/plugins/readerx.koplugin/old-marker")=="old readerx.koplugin")
local rename=os.rename;local injected=false
os.rename=function(a,b)
 if a==plan.stage.."/libraryx.koplugin" and not injected then injected=true;return nil,"injected failure" end
 return rename(a,b)
end
local good,err=pcall(U.apply,plan)
os.rename=rename
assert(injected and not good,tostring(err))
for _,p in ipairs(names) do assert(read(dir.."/plugins/"..p.."/old-marker")=="old "..p) end
assert(not lfs.attributes(paths.work.."/transaction"))
print("PASS interrupted directory swap rolls back all three modules")
assert(U.apply(plan)==m.version)
for _,p in ipairs(names) do assert(not lfs.attributes(dir.."/plugins/"..p.."/old-marker")) end
assert(U.hasRollback(paths) and read(dir.."/settings.reader.lua")=="keep all settings")
assert(read(dir.."/plugins/readerx.koplugin/_meta.lua"):find(m.version,1,true))
assert(read(dir.."/plugins/deluxe-sync.koplugin/i18n/ru.json"):find("синхронизац"))
assert(U.apply(U.rollbackPlan(paths))=="rollback")
for _,p in ipairs(names) do assert(read(dir.."/plugins/"..p.."/old-marker")=="old "..p) end
assert(read(dir.."/settings.reader.lua")=="keep all settings")
assert(U.apply(U.rollbackPlan(paths))=="rollback")
assert(read(dir.."/plugins/readerx.koplugin/_meta.lua"):find(m.version,1,true))
print("PASS verified full bundle install, rollback, redo, settings unchanged")
local A=require("ffi/archiver")
local function reject(entries)
 local path=dir.."/unsafe.zip";local w=A.Writer:new();assert(w:open(path,"zip"))
 for _,n in ipairs(entries) do assert(w:addFileFromMemory(n,"data")) end;w:close()
 local stage=dir.."/unsafe-stage-"..tostring(math.random(100000000));mk(stage)
 assert(not pcall(U.extract,path,stage,m.version))
end
reject({"readerx.koplugin/../../escape"})
reject({"other.koplugin/main.lua"})
reject({"readerx.koplugin/A.lua","readerx.koplugin/a.lua"})
reject({"readerx.koplugin/main.lua"})
print("PASS archive traversal, out-of-scope modules, case collisions, incomplete bundle rejected")

-- Channel selection and same-manifest download fallback.
local function id(url) return url:find("raw.githubusercontent.com",1,true) and "github" or "vps" end
local requests={}
local function manifest(url,sink)
 local channel=id(url);requests[#requests+1]=channel
 if channel=="github" then sink('{"partial":');error("closed")end
 sink(json.encode(m));sink(nil)
end
local selected,source=U.check(manifest,"auto")
assert(selected.version==m.version and source=="vps" and table.concat(requests,",")=="github,vps")
requests={};selected,source=U.check(manifest,"vps")
assert(source=="vps" and table.concat(requests,",")=="vps")
requests={};assert(not pcall(U.check,manifest,"github") and table.concat(requests,",")=="github")
print("PASS manifest partial response fallback; explicit modes never touch the other channel")
requests={}
local phases={}
local function progress(phase,n,total)phases[#phases+1]={phase,n,total}end
local function interrupted(url,sink)
 local channel=id(url);requests[#requests+1]=channel
 if channel=="github" then sink(data:sub(1,12345));error("closed") end
 fetch(url,sink)
end
local fallback=U.prepare(paths,m,interrupted,progress,"auto","github")
assert(fallback.source=="vps" and table.concat(requests,",")=="github,vps")
local reset=false
for _,p in ipairs(phases)do if p[1]=="update download vps" and p[2]==0 and p[3]==m.size then reset=true end end
assert(reset and read(fallback.tx.."/suite.zip")==data);U.discard(fallback)
print("PASS archive transfer restarts from zero after primary interruption with exact SHA-256")
requests={}
local function corrupted(url,sink)
 local channel=id(url);requests[#requests+1]=channel
 if channel=="vps" then sink("x"..data:sub(2));sink(nil)else fetch(url,sink)end
end
fallback=U.prepare(paths,m,corrupted,nil,"auto","vps")
assert(fallback.source=="github" and table.concat(requests,",")=="vps,github");U.discard(fallback)
requests={}
assert(not pcall(U.prepare,paths,m,corrupted,nil,"vps","vps") and table.concat(requests,",")=="vps")
print("PASS checked source tried first; digest mismatch can fall back but never in explicit mode")
for _,u in ipairs{
 "http://gptadmin.vigilante.website/readerx-updates/suite-update.json",
 "https://gptadmin.vigilante.website.evil/readerx-updates/suite-update.json",
 "https://gptadmin.vigilante.website/readerx-updates/../dav/suite-update.json",
 "https://gptadmin.vigilante.website/readerx-updates/ReaderX-Suite-1.1.5.zip?evil=1"
}do
 assert(not pcall(U.request,u,function()return 1 end))
end
print("PASS updater URL allowlist rejects other hosts, HTTP, traversal and arbitrary queries")
