local module=assert(os.getenv("RX111_MODULE"))
package.path=module.."/?.lua;"..package.path
local B=require("readerxbackup");local C=require("readerxcloud");local K=require("readerxcloudcrypto")
local W=require("readerxcloudworker");local json=require("json");local lfs=require("libs/libkoreader-lfs")
local base=assert(os.getenv("RX111_BASE"));local roots={data=base.."/data",package=base.."/package"}
assert(lfs.mkdir(roots.data));assert(lfs.mkdir(roots.package))
local function write(p,s)local f=assert(io.open(p,"wb"));assert(f:write(s));assert(f:close())end
local function read(p)local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
write(roots.data.."/settings.reader.lua","return { language='ru', synthetic='test value' }")
local url=assert(os.getenv("RX24_DAV"));local pwd="qa-test-password";local key="QA phrase, synthetic only"
local c=C.save(roots,url,"qa",{password=pwd})
C.forgetSession(roots);assert(C.load(roots).password==pwd)
local compact=B.create(roots,true);local name=compact:match("([^/]+)$")
local full=B.create(roots);local fname=full:match("([^/]+)$")
local original=read(compact);local originalFull=read(full)
local function task(op,n,encrypt,p,k)
 return {op=op,roots=roots,url=url,user="qa",password=p or pwd,key=k,name=n,encrypt=encrypt}
end
local function exec(t,mode)
 local work=C.work(roots)
 local launcher
 if mode=="failure"then launcher={"/bin/false"}
 elseif os.getenv("RX111_QEMU")then
  launcher={os.getenv("RX111_QEMU"),"-L","/usr/arm-linux-gnueabi",lfs.currentdir().."/luajit","-l","setupkoenv",module.."/readerxcloudworker_entry.lua",work}
 end
 local raw
 if mode=="direct"then raw=C.dispatch(t,work)
 else raw=W.run(C,t,work,launcher)end
 local phase=C.lastPhase(work);C.cleanup(work)
 assert(type(raw)=="string" and #raw>0)
 local x=json.decode(raw);assert(type(x.ok)=="boolean")
 return x,phase
end
assert(K.available())
local x,phase=exec(task("test",nil,true),"failure")
assert(not x.ok and x.error:find("worker exit",1,true) and phase=="worker startup")
print("PASS fresh worker abnormal exit has explicit diagnostic")
x,phase=exec(task("test",nil,true,"wrong"));assert(not x.ok and x.error:find("HTTP 401",1,true) and phase=="list PROPFIND",json.encode(x))
print("PASS fresh worker real TLS/HTTP authentication error retains phase")
assert(exec(task("test",nil,true)).ok)
assert(exec(task("upload",name,true,nil,key)).ok)
assert(exec(task("upload",fname,true,nil,key)).ok)
print("PASS fresh worker encrypted compact and full upload, readback and MOVE")
local avail=K.available;K.available=function()error("crypto called unexpectedly")end
assert(exec(task("upload",name,false),"direct").ok)
K.available=avail
assert(exec(task("upload",fname,false)).ok)
local rows=exec(task("list",nil,true));assert(rows.ok and #rows.result==4)
local seen={};for _,n in ipairs(rows.result)do local localname,encrypted=C.remoteInfo(n);assert(localname);seen[n]=true end
assert(seen[name] and seen[name..".rxcloud"] and seen[fname] and seen[fname..".rxcloud"])
assert(not exec(task("upload",fname,false)).ok)
print("PASS plain and encrypted formats coexist, crypto not called for plain, duplicate protected")
os.remove(compact);os.remove(full)
K.available=function()error("crypto called unexpectedly")end
assert(exec(task("download",name,false),"direct").ok);assert(read(compact)==original)
K.available=avail
assert(exec(task("download",fname,false)).ok);assert(read(full)==originalFull)
os.remove(compact);os.remove(full)
assert(not exec(task("download",name,true,nil,"wrong key phrase")).ok)
assert(exec(task("download",name,true,nil,key)).ok and read(compact)==original)
assert(exec(task("download",fname,true,nil,key)).ok and read(full)==originalFull)
assert(B.inspect(compact).compact==true and B.inspect(full).compact~=true)
print("PASS both formats restored with original bytes, wrong key rejected; plaintext independent of crypto")
for p in lfs.dir(B.folder(roots))do assert(not p:match("%.part$"),p)end
for _,p in ipairs{compact,full}do for _,f in ipairs(B.inspect(p).files)do assert(not f.name:find("readerx-cloud",1,true))end end
print("PASS no credential file or worker request in backups; transient files cleaned")
