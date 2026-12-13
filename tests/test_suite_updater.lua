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
 assert(url:match("ReaderX%-Suite%-beta%.14%.zip$"))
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
assert(read(dir.."/plugins/readerx.koplugin/_meta.lua"):find("beta.14",1,true))
assert(read(dir.."/plugins/deluxe-sync.koplugin/i18n/ru.json"):find("синхронизац"))
assert(U.apply(U.rollbackPlan(paths))=="rollback")
for _,p in ipairs(names) do assert(read(dir.."/plugins/"..p.."/old-marker")=="old "..p) end
assert(read(dir.."/settings.reader.lua")=="keep all settings")
assert(U.apply(U.rollbackPlan(paths))=="rollback")
assert(read(dir.."/plugins/readerx.koplugin/_meta.lua"):find("beta.14",1,true))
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
