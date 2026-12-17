-- Explicit HTTPS WebDAV cloud backup. Optional local-only credentials, never archived.
-- Never trust a returned href as a URL; filenames are validated and appended
-- to the configured collection. Plain ZIP only with explicit opt-out; no remote deletes
-- except our own uncommitted upload staging object.
local lfs=require("libs/libkoreader-lfs")
local ffi=require("ffi")
local bit=require("bit")
require("ffi/posix_h")
pcall(ffi.cdef,"int chmod(const char *path, unsigned int mode);")
local B=require("readerxbackup")
local C=require("readerxcloudcrypto")
local sha=require("ffi/sha2")
local json=require("json")
local M={}
local function mode(p)return lfs.symlinkattributes(p,"mode")end
function M.validName(name)
 if type(name)~="string" or #name>96 then return false end
 return name:match("^koreader%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-%x+%.zip$")~=nil
     or name:match("^settings%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-%x+%.zip$")~=nil
end
function M.config(url,user)
 assert(type(url)=="string" and #url<=1024 and not url:find("[%c%s\\?#]"),"HTTPS WebDAV collection URL required")
 local authority,path=url:match("^https://([^/]+)(/.*)$")
 if not authority then authority=url:match("^https://([^/]+)$");path="/" end
 assert(authority,"HTTPS WebDAV collection URL required")
 local host,port=authority:match("^([%w%.%-]+):(%d+)$")
 host=host or authority:match("^([%w%.%-]+)$")
 assert(host and host:find("%.") and not host:match("^%d+%.%d+%.%d+%.%d+$"),"use a DNS hostname with a valid HTTPS certificate")
 assert(not port or tonumber(port)>=1 and tonumber(port)<=65535,"invalid HTTPS port")
 assert(not path:find("//",1,true),"invalid collection path")
 assert(type(user)=="string" and #user<=256 and not user:find("[%c:]"),"invalid WebDAV username")
 return {url="https://"..authority:lower()..path:gsub("/+$","").."/",host=host:lower(),user=user}
end
-- Local-only config outside the full and compact archive allowlists.
-- Remembering credentials is explicit. On shared/FAT storage chmod is only
-- best effort; the UI warns that this is not a hardware-backed secret store.
local session={}
local function configPath(roots)return roots.data.."/readerx-cloud.json"end
local function binding(c)return c.url.."\n"..c.user end
local function validPassword(x)return type(x)=="string" and #x<=2048 and not x:find("%z") end
function M.load(roots)
 local p=configPath(roots)
 if mode(p)~="file" then return nil end
 local f=io.open(p,"rb");if not f then return nil end
 local s=f:read(32769);f:close()
 if not s or #s>32768 then return nil end
 local ok,c=pcall(function()
  local x=json.decode(s);local cfg=M.config(x.url,x.user)
  local memory=session[p]
  if memory and memory.binding~=binding(cfg) then session[p]=nil;memory=nil end
  cfg.encrypt=x.encrypt~=false
  cfg.remember_password=validPassword(x.password)
  cfg.remember_key=C.validPassword(x.key)
  if cfg.remember_password then cfg.password=x.password end
  if cfg.remember_key then cfg.key=x.key end
  if memory then
   if memory.password~=nil then cfg.password=memory.password end
   if memory.key~=nil then cfg.key=memory.key end
  end
  return cfg
 end)
 return ok and c or nil
end
function M.save(roots,url,user,options)
 local c=M.config(url,user);local p=configPath(roots);options=options or {}
 assert(options.password==nil or validPassword(options.password),"invalid WebDAV password")
 assert(options.key==nil or C.validPassword(options.key),"invalid archive encryption password")
 assert(not mode(p) or mode(p)=="file","unsafe cloud config")
 assert(not mode(p..".part"),"unsafe cloud config temporary file")
 local obj={url=c.url,user=c.user,encrypt=options.encrypt~=false}
 if options.remember_password~=false and options.password~=nil then obj.password=options.password end
 if options.remember_key and options.key~=nil then obj.key=options.key end
 local encoded=json.encode(obj)
 local fd=ffi.C.open(p..".part",bit.bor(ffi.C.O_WRONLY,ffi.C.O_CREAT,ffi.os=="OSX" and 2048 or 128),ffi.cast("unsigned int",384))
 assert(fd>=0,"cloud config create failed")
 local ok=pcall(function()
  local offset=0
  while offset<#encoded do
   local n=tonumber(ffi.C.write(fd,encoded:sub(offset+1),#encoded-offset))
   assert(n and n>0,"cloud config write failed");offset=offset+n
  end
  assert(ffi.C.fsync(fd)==0,"cloud config sync failed")
 end)
 local closed=ffi.C.close(fd)
 if not ok or closed~=0 then os.remove(p..".part");error("cloud config write failed") end
 if not os.rename(p..".part",p) then os.remove(p..".part");error("cloud config rename failed") end
 session[p]={binding=binding(c),password=options.password,key=options.key}
 return assert(M.load(roots))
end
function M.forgetSession(roots)session[configPath(roots)]=nil end
function M.test(c,password)
 -- PROPFIND is a read-only authenticated operation on the actual collection.
 M.list(c,password)
 return true
end
local function matches(host,name)
 name=name:lower()
 return name==host or (name:sub(1,2)=="*." and host:match("^[^.]+%.(.+)$")==name:sub(3))
end
function M.request(c,password,method,suffix,headers,source,sink)
 assert(type(password)=="string" and #password<=2048 and not password:find("%z"),"invalid WebDAV password")
 assert(not suffix or suffix:match("^[%w%.%-]+$"),"unsafe remote filename")
 local https=require("ssl.https");local http=require("socket.http")
 assert(not http.PROXY,"HTTP proxy not supported for cloud backups")
 local old=https.TIMEOUT;https.TIMEOUT=30
 local n=0;local deadline=os.time()+1800
 local ok,a,b,response_headers=pcall(function()
  local tcp=https.tcp{verify="peer",cafile=require("readerxupdater").caFile(),protocol="any",
      options={"all","no_sslv2","no_sslv3","no_tlsv1","no_tlsv1_1"}}
  headers=headers or {};headers["User-Agent"]="ReaderX-Cloud";headers["Accept-Encoding"]="identity"
  return http.request{url=c.url..(suffix or ""),method=method,redirect=false,user=c.user,password=password,headers=headers,
   create=function()
    local conn=tcp();local connect=conn.connect
    conn.connect=function(self,host,port)
     assert(host:lower()==c.host,"unexpected HTTPS host")
     local connected,err=connect(self,host,port)
     if not connected then self:close();return nil,err end
     local cert=assert(self:getpeercertificate(),"missing peer certificate")
     local san=cert:extensions()["2.5.29.17"];local valid=false
     for _,name in ipairs(san and san.dNSName or {}) do if matches(c.host,name) then valid=true;break end end
     if not valid then self:close();error("TLS hostname mismatch") end
     return connected
    end
    return conn
   end,
   source=source and function()
    assert(os.time()<=deadline,"cloud transfer time limit")
    return source()
   end or nil,
   sink=function(chunk,err)
    assert(os.time()<=deadline,"cloud transfer time limit")
    if chunk then n=n+#chunk;assert(n<=C.MAX+52,"cloud response too large") end
    if sink then return sink(chunk,err) end
    assert(n<=1024*1024,"cloud response too large");return 1
   end}
 end)
 https.TIMEOUT=old
 -- Report a safe category rather than raw URL, header, or password.
 if not (ok and a and tonumber(b)) then
  local e=tostring(ok and b or a):lower()
  local why=e:find("timeout",1,true) and "timeout"
   or (e:find("certificate",1,true) or e:find("tls",1,true) or e:find("ssl",1,true)) and "TLS/certificate"
   or (e:find("host",1,true) or e:find("name resolution",1,true)) and "DNS/hostname"
   or e:find("closed",1,true) and "connection closed" or "connection/transfer"
  error("WebDAV "..method..": "..why,0)
 end
 return tonumber(b),response_headers
end
local function expect(code,...)
 for _,x in ipairs{...} do if code==x then return end end
 error("WebDAV HTTP "..tostring(code),0)
end
function M.remoteInfo(remote)
 if type(remote)~="string" then return nil end
 local name=remote:match("^(.*)%.rxcloud$")
 local encrypted=name~=nil;name=name or remote
 if not M.validName(name)then return nil end
 return name,encrypted
end
function M.list(c,password)
 local body='<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/></d:prop></d:propfind>'
 local chunks,n={},0;local sent=false
 expect(M.request(c,password,"PROPFIND",nil,{["Depth"]="1",["Content-Type"]="application/xml",["Content-Length"]=#body},function()
  if not sent then sent=true;return body end
 end,function(b)
  if b then n=n+#b;assert(n<=2*1024*1024,"cloud catalog too large");chunks[#chunks+1]=b end;return 1
 end),207)
 local rows,seen={},{}
 local xml=table.concat(chunks)
 for href in xml:gmatch("<[%w_:%.-]*href%s*[^>]*>([^<]+)</[%w_:%.-]*href%s*>") do
  local remote=href:match("/([^/]+)$") or href
  if M.remoteInfo(remote) and not seen[remote] then seen[remote]=true;rows[#rows+1]=remote;assert(#rows<=1000,"cloud catalog limit")end
 end
 table.sort(rows,function(a,b)
  local x,y=a:match("%-(%d+%-%d+)%-"),b:match("%-(%d+%-%d+)%-")
  if x==y then return a>b end;return x>y
 end)
 return rows
end
local function digest(path,progress)
 local f=assert(io.open(path,"rb"));local h=sha.sha256();local n=0
 local size=lfs.attributes(path,"size")
 if progress then progress(0,size) end
 while true do local b=f:read(65536);if not b then break end;n=n+#b;h(b);if progress then progress(n,size)end end
 f:close();return h(),n
end
function M.work(roots)
 return B.folder(roots).."/cloud-"..require("readerxdevice").newId()
end
local function cleanArchives(work)
 for _,s in ipairs{".encrypted.part",".plain.part"} do
  if mode(work..s)=="file" then os.remove(work..s) end
 end
end
function M.cleanup(work)
 cleanArchives(work)
 for _,s in ipairs{".status.part",".result.part",".request.part",".progress.part",".progress-next.part"} do
  if mode(work..s)=="file" then os.remove(work..s)end
 end
end
function M.phase(work,value)
 if not work then return end
 local p=work..".status.part"
 if mode(p) and mode(p)~="file" then return end
 local f=io.open(p,"wb");if f then f:write(value);f:close()end
end
function M.lastPhase(work)
 local p=work..".status.part"
 if mode(p)~="file"then return "startup" end
 local f=io.open(p,"rb");if not f then return "startup"end
 local s=f:read(128);f:close();return s and s:match("^[%w_ %-]+$") and s or "startup"
end
-- A bounded, credential-free progress channel. Keep the existing phase
-- diagnostics independent. The producer replaces a closed file, never an
-- unlinked open descriptor. At most one sample per second plus phase changes.
function M.reporter(work)
 local previous,when,last_total,last_done,last_files
 return function(phase,done,total,files,file_total)
  if not work then return end
  local now=os.time()
  local complete=(total and done==total and last_done~=done) or (file_total and files==file_total and last_files~=files)
  if previous==phase and when==now and last_total==total and not complete then return end
  if previous~=phase then M.phase(work,phase) end
  previous,when,last_total,last_done,last_files=phase,now,total,done,files
  local path=work..".progress.part";local tmp=work..".progress-next.part"
  if (mode(path) and mode(path)~="file") or (mode(tmp) and mode(tmp)~="file") then return end
  local f=io.open(tmp,"wb")
  if f then
   local ok=f:write(json.encode({phase=phase,done=done,total=total,files=files,file_total=file_total}))
   local closed=f:close()
   if ok and closed then os.rename(tmp,path) else os.remove(tmp) end
  end
 end
end
function M.progress(work)
 local path=work..".progress.part"
 if mode(path)~="file" then return {phase=M.lastPhase(work)} end
 local f=io.open(path,"rb");if not f then return {phase=M.lastPhase(work)} end
 local raw=f:read(1024);f:close()
 local ok,value=pcall(json.decode,raw or "")
 if ok and type(value)=="table" and type(value.phase)=="string" then return value end
 return {phase=M.lastPhase(work)}
end
local function kind(name,m)
 return (name:match("^settings%-")~=nil)==(m.compact==true)
end
function M.upload(roots,c,password,key,name,work)
 assert(M.validName(name),"invalid archive name")
 local path=B.folder(roots).."/"..name
 local encrypted=c.encrypt~=false
 local payload=encrypted and work..".encrypted.part" or path
 local remote=name..(encrypted and ".rxcloud" or "")
 local stage=remote.."-"..require("readerxdevice").newId()..".part"
 local input;local staged=false
 local report=M.reporter(work)
 local ok,result=pcall(function()
  report("inspect");local m=B.inspect(path,nil,report);assert(kind(name,m),"archive type mismatch")
  if encrypted then report("encrypt");C.transform(path,payload,key,name,true,function(n,total)report("encrypt",n,total)end)end
  report("hash");local hash,size=digest(payload,function(n,total)report("hash",n,total)end)
  assert(size>0 and size<=C.MAX+52,"cloud archive size limit")
  input=assert(io.open(payload,"rb"))
  report("upload PUT",0,size)
  local sent=0
  expect(M.request(c,password,"PUT",stage,{["Content-Length"]=size,["Content-Type"]="application/octet-stream",["If-None-Match"]="*"},function()
   local b=input:read(65536)
   if b then sent=sent+#b;report("upload PUT",sent,size)else report("upload response")end
   return b
  end),200,201,204)
  staged=true;input:close();input=nil
  report("verify GET",0,size)
  local h=sha.sha256();local n=0
  expect(M.request(c,password,"GET",stage,nil,nil,function(b)if b then n=n+#b;assert(n<=size,"upload verification size mismatch");h(b);report("verify GET",n,size)end;return 1 end),200)
  assert(n==size and h()==hash,"cloud upload verification failed")
  report("publish MOVE")
  expect(M.request(c,password,"MOVE",stage,{["Destination"]=c.url..remote,["Overwrite"]="F"}),201,204)
  staged=false
  report("done")
  return name
 end)
 if input then input:close() end
 if staged then pcall(M.request,c,password,"DELETE",stage) end
 cleanArchives(work)
 if not ok then error(result,0) end
 return result
end
function M.download(roots,c,password,key,name,work,encrypted)
 if encrypted==nil then encrypted=true end
 if encrypted then local available,reason=C.available();assert(available,reason)end
 assert(M.validName(name),"invalid archive name")
 local cipher=work..".encrypted.part";local plain=work..".plain.part";local output
 local payload=encrypted and cipher or plain
 local report=M.reporter(work)
 local ok,result=pcall(function()
  report("download GET")
  local remote=name..(encrypted and ".rxcloud" or "")
  local received,total=0,nil
  -- HEAD is optional; a server without a trustworthy size still shows bytes.
  local head,code,headers=pcall(M.request,c,password,"HEAD",remote)
  if head and code==200 and type(headers)=="table" then
   local size=tonumber(headers["content-length"]);if size and size>0 and size<=C.MAX+52 and size%1==0 then total=size end
  end
  report("download GET",0,total)
  assert(not mode(payload),"unsafe temporary path")
  output=assert(io.open(payload,"wb"));pcall(ffi.C.chmod,payload,384)
  expect(M.request(c,password,"GET",remote,nil,nil,function(b)
   if b then assert(output:write(b));received=received+#b;if total and received>total then total=nil end;report("download GET",received,total)end;return 1
  end),200)
  assert(output:close());output=nil
  if encrypted then report("decrypt");C.transform(cipher,plain,key,name,false,function(n,total)report("decrypt",n,total)end)end
  report("inspect")
  assert(kind(name,B.inspect(plain,nil,report)),"archive type mismatch")
  report("save")
  local dest=B.folder(roots).."/"..name
  if mode(dest) then
   assert(mode(dest)=="file" and digest(dest)==digest(plain),"local archive name collision")
  else
   local fd=ffi.C.open(plain,ffi.C.O_RDONLY);assert(fd>=0,"cannot sync archive")
   local rc=ffi.C.fsync(fd);ffi.C.close(fd);assert(rc==0,"cannot sync archive")
   assert(os.rename(plain,dest),"cannot publish downloaded archive")
  end
  report("done")
  return name
 end)
 if output then output:close() end
 cleanArchives(work)
 if not ok then error(result,0) end
 return result
end
-- Explicit structured outcome, no LuaJIT buffer/table.pack dependency.
function M.dispatch(task,work)
 local ok,result=pcall(function()
  local cfg=M.config(task.url,task.user);cfg.encrypt=task.encrypt~=false
  M.phase(work,"startup")
  if task.op=="list" or task.op=="test" then
   M.phase(work,"list PROPFIND")
   if task.op=="test"then return M.test(cfg,task.password)end
   return M.list(cfg,task.password)
  elseif task.op=="upload" then
   return M.upload(task.roots,cfg,task.password,task.key,task.name,work)
  elseif task.op=="download" then
   return M.download(task.roots,cfg,task.password,task.key,task.name,work,task.encrypt~=false)
  end
  error("unknown cloud operation",0)
 end)
 return json.encode(ok and {ok=true,result=result} or {ok=false,error=tostring(result):sub(1,2048),phase=M.lastPhase(work)})
end
return M
