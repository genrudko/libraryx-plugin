local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"));package.path=root.."/readerx.koplugin/?.lua;"..package.path
local B=require("readerxbackup");local C=require("readerxcloud");local lfs=require("libs/libkoreader-lfs")
local base=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
local roots={data=base.."/data",package=base.."/package"}
assert(lfs.mkdir(roots.data));assert(lfs.mkdir(roots.package))
local function write(p,s)local f=assert(io.open(p,"wb"));assert(f:write(s));assert(f:close())end
local function read(p)local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
write(roots.data.."/settings.reader.lua","return { language='ru' }")
local url="https://test.example/dav/"
local path=roots.data.."/readerx-cloud.json"
C.save(roots,url,"qa")
assert(C.load(roots).password==nil and C.load(roots).encrypt==true)
local secret="synthetic webdav secret";local key="synthetic archive encryption key"
C.save(roots,url,"qa",{password=secret,key=key,remember_password=false})
assert(C.load(roots).password==secret and C.load(roots).key==key)
assert(not read(path):find(secret,1,true) and not read(path):find(key,1,true))
C.forgetSession(roots);assert(C.load(roots).password==nil and C.load(roots).key==nil)
C.save(roots,url,"qa",{password=secret,key=key,remember_password=true,remember_key=true})
C.forgetSession(roots);local c=C.load(roots)
assert(c.password==secret and c.key==key and c.remember_password and c.remember_key)
assert(lfs.attributes(path,"permissions")=="rw-------","secret config permissions")
local full=B.create(roots);local compact=B.create(roots,true)
for _,p in ipairs{full,compact} do
 for _,f in ipairs(B.inspect(p).files)do assert(not f.name:find("readerx-cloud",1,true)) end
end
C.save(roots,url,"qa",{password=secret,key=key,remember_password=true})
C.forgetSession(roots);c=C.load(roots);assert(c.password==secret and c.key==nil and not c.remember_key)
C.save(roots,"https://other.example/dav/","qa")
assert(C.load(roots).password==nil)
C.save(roots,url,"qa",{password=secret,key=key,remember_password=true,remember_key=true})
C.save(roots,url,"qa",{});C.forgetSession(roots);assert(C.load(roots).password==nil and C.load(roots).key==nil)
assert(not read(path):find(secret,1,true) and not read(path):find(key,1,true))
assert(not pcall(C.save,roots,url,"qa",{key="short",remember_key=true}))
C.save(roots,url,"qa",{password=secret,encrypt=false})
C.forgetSession(roots);c=C.load(roots)
assert(c.password==secret and c.remember_password and c.encrypt==false and c.key==nil)
C.save(roots,url,"qa",{password=secret,encrypt=true})
C.forgetSession(roots);assert(C.load(roots).encrypt==true)
print("PASS password remembered by default across restart; explicit encryption opt-out persists")
print("PASS legacy settings, session-only, restart persistence, separate remember flags, mode 0600, full/compact exclusion, address change, forget, invalid key")
