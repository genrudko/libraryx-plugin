local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"));package.path=root.."/readerx.koplugin/?.lua;"..package.path
local B=require("readerxbackup");local C=require("readerxcloud");local K=require("readerxcloudcrypto");local lfs=require("libs/libkoreader-lfs")
local base=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
local roots={data=base.."/data",package=base.."/package"}
local function mkdir(p)if lfs.attributes(p,"mode")then return end;mkdir(p:match("^(.*)/[^/]+$"));assert(lfs.mkdir(p))end
local function write(p,s)mkdir(p:match("^(.*)/[^/]+$"));local f=assert(io.open(p,"wb"));assert(f:write(s));assert(f:close())end
local function read(p)local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
write(roots.data.."/settings.reader.lua","return { font = 'test', readerx_enabled = true }")
write(roots.data.."/settings/deluxe-sync/settings.lua","return { data = {device_id='qa',secret='only synthetic'} }")
write(roots.package.."/fonts/test.ttf",string.rep("synthetic-font",30000))
write(roots.package.."/plugins/readerx.koplugin/main.lua","return {}")
assert(K.available())
local url=assert(os.getenv("RX24_DAV"));local key="QA phrase, synthetic only"
local c=C.save(roots,url,"qa")
assert(C.load(roots).url==url)
assert(not C.config or not pcall(C.config,"http://host.example/", "qa"))
assert(not pcall(C.config,"https://qa@host.example/", "qa"))
assert(not pcall(C.config,"https://host.example/?secret=1", "qa"))
assert(not C.validName("../settings.zip"))
local full=B.create(roots);local compact=B.create(roots,true)
local name=full:match("([^/]+)$");local cname=compact:match("([^/]+)$")
local function manifestNoConfig(path)
 for _,f in ipairs(B.inspect(path).files)do assert(not f.name:find("readerx-cloud.json",1,true))end
end
manifestNoConfig(full);manifestNoConfig(compact)
local encrypted=base.."/local-test.rxcloud";local decrypted=base.."/decrypted.zip"
assert(K.transform(full,encrypted,key,name,true))
assert(read(encrypted):sub(1,8)=="RXCB0001" and not read(encrypted):find("only synthetic",1,true))
assert(K.transform(encrypted,decrypted,key,name,false) and read(decrypted)==read(full))
assert(not pcall(K.transform,encrypted,base.."/bad.zip","incorrect password",name,false))
assert(not lfs.attributes(base.."/bad.zip"))
assert(not pcall(K.transform,encrypted,base.."/bad.zip",key,cname,false))
local data=read(encrypted);write(base.."/tampered",data:sub(1,-2)..string.char((data:byte(-1)+1)%256))
assert(not pcall(K.transform,base.."/tampered",base.."/bad.zip",key,name,false))
assert(not lfs.attributes(base.."/bad.zip"))
print("PASS encryption roundtrip, wrong key, filename binding, tampered tag, no configuration in archive")
-- Direct core tests own the diagnostic workspace; UI cleans it in M.run.
local function operation(fn,...)
 local work=C.work(roots)
 local args={...};args[#args+1]=work
 local ok,value=pcall(fn,unpack(args))
 C.cleanup(work)
 if not ok then error(value,0)end
 return value
end
local U=require("readerxupdater");U.caFile=function()return assert(os.getenv("RX24_CA"))end
local pwd="qa-test-password"
assert(not pcall(C.list,c,"wrong"))
assert(#C.list(c,pwd)==0)
assert(operation(C.upload,roots,c,pwd,key,name)==name)
assert(operation(C.upload,roots,c,pwd,key,cname)==cname)
local rows=C.list(c,pwd);assert(#rows==2)
assert(not pcall(operation,C.upload,roots,c,pwd,key,name))
assert(#C.list(c,pwd)==2)
local datafull=read(full);local datacompact=read(compact)
os.remove(full);os.remove(compact)
assert(not pcall(operation,C.download,roots,c,pwd,"wrong key phrase",name))
assert(not lfs.attributes(full))
assert(operation(C.download,roots,c,pwd,key,name)==name)
assert(operation(C.download,roots,c,pwd,key,cname)==cname)
assert(read(full)==datafull and read(compact)==datacompact)
assert(B.inspect(full).compact~=true and B.inspect(compact).compact==true)
local plan=B.prepare(roots,name);B.discard(plan)
plan=B.prepare(roots,cname);B.discard(plan)
assert(operation(C.download,roots,c,pwd,key,name)==name)
-- Correctly trusted certificate with a different DNS name must still fail.
local bad=C.config(url:gsub("localhost.localdomain","localhost.localdomain."),"qa")
assert(not pcall(C.list,bad,pwd))
for p in lfs.dir(B.folder(roots))do assert(not p:match("%.part$"),p)end
print("PASS HTTPS WebDAV actual auth/list/PUT/GET/verify/MOVE, duplicate protection, full and compact download, validated restore stages, TLS hostname rejection")
