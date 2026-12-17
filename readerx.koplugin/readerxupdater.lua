-- ReaderX Suite updater. Two fixed HTTPS feeds, verified archive, and a
-- three-directory transaction after the native reader has shut down.
local lfs=require("libs/libkoreader-lfs")
local ffi=require("ffi")
local sha=require("ffi/sha2")
local json=require("json")
local Archive=require("ffi/archiver")
local lib=ffi.loadlib("archive","13")
local M={VERSION="1.1.5"}
-- PluginLoader may use an absolute external-storage path on Android.
-- Resolve relative source paths once, while loading, not at request time.
local source=debug.getinfo(1,"S").source
assert(source:sub(1,1)=="@","ReaderX updater must be loaded from a file")
local sourcepath=source:sub(2)
if sourcepath:sub(1,1)~="/" then sourcepath=lfs.currentdir().."/"..sourcepath end
local module_dir=assert(sourcepath:match("^(.*)/[^/]+$"))
local CA_FILE=module_dir.."/certs/ca-bundle.crt"
function M.caFile()
 local f=io.open(CA_FILE,"rb")
 if not f then error("ReaderX CA bundle missing: "..CA_FILE.."; reinstall the complete Suite",0) end
 local header=f:read(4096);f:close()
 assert(header and header:find("-----BEGIN CERTIFICATE-----",1,true),"ReaderX CA bundle invalid")
 return CA_FILE
end
local channels={
 github={base="https://raw.githubusercontent.com/genrudko/libraryx-plugin/readerx-suite-updates/artifacts/",host="raw.githubusercontent.com",label="GitHub"},
 vps={base="https://gptadmin.vigilante.website/readerx-updates/",host="gptadmin.vigilante.website",label="VigilaNTe (VPS)"},
}
local function order(selection,preferred)
 if selection=="github" or selection=="vps" then return {selection} end
 assert(selection==nil or selection=="auto","unknown update channel")
 return preferred=="vps" and {"vps","github"} or {"github","vps"}
end
function M.channel()
 local v=G_reader_settings and G_reader_settings:readSetting("readerx_update_channel")
 return channels[v] and v or "auto"
end
function M.setChannel(v)
 assert(v=="auto" or channels[v],"unknown update channel")
 G_reader_settings:saveSetting("readerx_update_channel",v);G_reader_settings:flush()
end
function M.channelLabel(id)
 return channels[id] and channels[id].label or "Automatic"
end
local function failure(id,err)
 return M.channelLabel(id)..": "..tostring(err):match("^[^\r\n]*"):sub(1,500)
end
local names={"readerx.koplugin","libraryx.koplugin","deluxe-sync.koplugin"}
local modules={};for _,n in ipairs(names) do modules[n]=true end
local LIMIT=32*1024*1024
local function mode(p) return lfs.symlinkattributes(p,"mode") end
local function parent(p) return assert(p:match("^(.*)/[^/]+$")) end
local function guard(p)
 while p~="" and p~="/" do
  assert(mode(p)~="link","unsafe symbolic link: "..p);p=parent(p)
 end
end
local function mkdir(p)
 if p=="" or p=="/" then return end
 if mode(p) then assert(mode(p)=="directory","not a directory: "..p);return end
 mkdir(parent(p));assert(lfs.mkdir(p))
end
local function remove(p)
 if mode(p)=="directory" then
  for n in lfs.dir(p) do if n~="." and n~=".." then remove(p.."/"..n) end end
  assert(lfs.rmdir(p))
 elseif mode(p) then assert(os.remove(p)) end
end
local function read(p,max)
 local f=assert(io.open(p,"rb"));local s=f:read(max+1);f:close()
 assert(s and #s<=max,"file too large or empty");return s
end
local function write(p,s)
 local f=assert(io.open(p,"wb"));local ok,err=f:write(s);local closed=f:close();assert(ok and closed,err)
end
local function syncfile(p)
 local fd=ffi.C.open(p,ffi.C.O_RDONLY);assert(fd>=0,"cannot open downloaded file")
 local rc=ffi.C.fsync(fd);ffi.C.close(fd);assert(rc==0,"file sync failed")
end
local function nonce()
 local f=assert(io.open("/dev/urandom","rb"));local b=assert(f:read(8));f:close()
 return (b:gsub(".",function(c)return string.format("%02x",c:byte()) end))
end
function M.paths(plugin_path)
 local p=plugin_path
 if p:sub(1,1)~="/" then p=lfs.currentdir().."/"..p end
 local parts={};for s in p:gmatch("[^/]+") do assert(s~="..","unsafe path");if s~="." then parts[#parts+1]=s end end
 p="/"..table.concat(parts,"/")
 assert(p:match("/readerx%.koplugin$"),"unexpected ReaderX location")
 local root=parent(p);guard(root)
 for _,n in ipairs(names) do assert(mode(root.."/"..n)=="directory","install all three Suite plugins first: "..n) end
 local work=root.."/.readerx-suite-update";guard(work);mkdir(work)
 return {root=root,work=work}
end
local function parse(v)
 if type(v)~="string" or #v>40 then return end
 local a,b,c,n=v:match("^(%d+)%.(%d+)%.(%d+)%-beta%.(%d+)$")
 if not a then a,b,c=v:match("^(%d+)%.(%d+)%.(%d+)$");n="1000000" end
 if not a then return end
 local t={tonumber(a),tonumber(b),tonumber(c),tonumber(n)}
 for _,x in ipairs(t) do if x>1000000 then return end end
 if n~="1000000" and t[4]>=1000000 then return end
 return t
end
function M.newer(a,b)
 a,b=parse(a),parse(b);if not a or not b then return false end
 for i=1,4 do if a[i]~=b[i] then return a[i]>b[i] end end
 return false
end
function M.filename(v)
 assert(parse(v),"invalid release version")
 local beta=v:match("%-beta%.(%d+)$")
 return beta and "ReaderX-Suite-beta."..beta..".zip" or "ReaderX-Suite-"..v..".zip"
end
function M.validate(m)
 assert(type(m)=="table" and m.schema==1 and parse(m.version),"invalid release manifest")
 assert(m.file==M.filename(m.version),"unexpected update filename")
 assert(type(m.size)=="number" and m.size%1==0 and m.size>0 and m.size<=LIMIT,"invalid download size")
 assert(type(m.sha256)=="string" and #m.sha256==64 and m.sha256:match("^[0-9a-f]+$"),"invalid SHA-256")
 assert(m.notes==nil or (type(m.notes)=="string" and #m.notes<=4000),"invalid release notes")
 return m
end
-- LuaSec 1.3.2 does not verify the hostname automatically, even with
-- verify=peer. Check the DNS SAN ourselves; do not allow redirects.
local function matches(host,name)
 name=name:lower()
 return name==host or (name:sub(1,2)=="*." and host:match("^[^.]+%.(.+)$")==name:sub(3))
end
function M.request(url,sink)
 assert(type(url)=="string" and not url:find("[%c%s]"),"untrusted URL")
 local channel,tail
 for _,c in pairs(channels) do
  if url:sub(1,#c.base)==c.base then channel=c;tail=url:sub(#c.base+1);break end
 end
 assert(channel and (tail=="suite-update.json" or tail:match("^suite%-update%.json%?check=%x+$")
  or tail:match("^ReaderX%-Suite%-%d+%.%d+%.%d+%.zip$") or tail:match("^ReaderX%-Suite%-beta%.%d+%.zip$")),"untrusted update URL")
 local https=require("ssl.https");local http=require("socket.http")
 local old=https.TIMEOUT;https.TIMEOUT=12
 local ok,a,b=pcall(function()
  local tcp=https.tcp{verify="peer",cafile=M.caFile(),protocol="any",
      options={"all","no_sslv2","no_sslv3","no_tlsv1","no_tlsv1_1"}}
  return http.request{url=url,redirect=false,headers={["User-Agent"]="ReaderX-Suite",["Accept-Encoding"]="identity"},
   create=function()
    local c=tcp();local connect=c.connect
    c.connect=function(self,host,port)
     assert(host==channel.host,"unexpected HTTPS host")
     local connected,err=connect(self,host,port)
     if not connected then self:close();return nil,err end
     local cert=assert(self:getpeercertificate(),"missing peer certificate")
     local san=cert:extensions()["2.5.29.17"];local valid=false
     for _,name in ipairs(san and san.dNSName or {}) do if matches(host,name) then valid=true;break end end
     if not valid then self:close();error("TLS hostname mismatch") end
     return connected
    end
    return c
   end,sink=sink}
 end)
 https.TIMEOUT=old
 assert(ok,a);assert(a and tonumber(b)==200,"HTTPS request failed: "..tostring(b))
end
function M.check(request,selection,progress)
 local fetch=request or M.request
 local errors={}
 for _,id in ipairs(order(selection)) do
  if progress then progress("update check "..id)end
  local ok,m=pcall(function()
   local data,n={},0
   fetch(channels[id].base.."suite-update.json"..(request and "" or "?check="..nonce()),function(chunk)
    if chunk then n=n+#chunk;assert(n<=16384,"manifest too large");data[#data+1]=chunk end
    return 1
   end)
   return M.validate(json.decode(table.concat(data)))
  end)
  if ok then return m,id end
  errors[#errors+1]=failure(id,m)
 end
 error(table.concat(errors,"\n"),0)
end
local function digest(path)
 local f=assert(io.open(path,"rb"));local h=sha.sha256();local size=0
 while true do local b=f:read(65536);if not b then break end;size=size+#b;h(b) end
 f:close();return h(),size
end
local function safe(path)
 if type(path)~="string" or #path>500 or path:find("[%c\\]") or path:find("//",1,true) or path:find(":",1,true) then return false end
 local root,rel=path:match("^([^/]+)/(.+)$")
 if not modules[root] or rel:sub(-1)=="/" then return false end
 for p in rel:gmatch("[^/]+") do if p=="." or p==".." or p:sub(-1)=="." or p:sub(-1)==" " then return false end end
 return true
end
local function checktree(stage,version)
 for _,name in ipairs(names) do
  assert(mode(stage.."/"..name.."/main.lua")=="file" and mode(stage.."/"..name.."/_meta.lua")=="file","missing module "..name)
 end
 assert(mode(stage.."/deluxe-sync.koplugin/i18n/ru.json")=="file","missing Russian localization")
 local meta=read(stage.."/readerx.koplugin/_meta.lua",16384)
 assert(meta:match('version%s*=%s*"([^"]+)"')==version,"release version does not match package")
end
function M.extract(zip,stage,version,progress)
 local r=Archive.Reader:new();local out;local files={}
 local ok,err=xpcall(function()
  assert(r:open(zip),r.err)
  local seen,total,n={},0,0
  if progress then progress("update extract",0,nil,0)end
  local buf=ffi.new("uint8_t[65536]")
  for e in r:iterate() do
   local path=e.path;local size=tonumber(e.size)
   assert(safe(path) and e.mode=="file" and not seen[path:lower()],"unsafe update entry: "..tostring(path))
   assert(size>=0 and size<=16*1024*1024,"entry too large")
   seen[path:lower()]=true;total=total+size;n=n+1
   assert(total<=64*1024*1024 and n<=5000,"update extraction limit")
   local dest=stage.."/"..path;guard(dest);mkdir(parent(dest));assert(not mode(dest),"duplicate update path")
   out=assert(io.open(dest,"wb"));local got=0;local hash=sha.sha256()
   while true do
    local count=tonumber(lib.archive_read_data(r.archive,buf,65536))
    assert(count>=0,"archive read/CRC error")
    if count==0 then break end
    got=got+count;assert(got<=size,"archive entry overflow")
    local b=ffi.string(buf,count);assert(out:write(b));hash(b)
   end
   assert(got==size and out:close(),"short archive entry");out=nil
   files[#files+1]={path=path,sha=hash(),size=size}
   if progress then progress("update extract",total,nil,n)end
  end
  assert(not r.err,r.err);checktree(stage,version)
 end,debug.traceback)
 if out then out:close() end;r:close()
 if not ok then error(err,0) end
 return files
end
function M.prepare(paths,m,request,progress,selection,preferred)
 M.validate(m);assert(M.newer(m.version,M.VERSION),"update is not newer")
 local tx=paths.work.."/incoming-"..nonce();guard(tx);assert(not mode(tx));mkdir(tx)
 local zip=tx.."/suite.zip";local stage=tx.."/new";mkdir(stage)
 local out
 local ok,plan=xpcall(function()
  local fetch=request or M.request
  local errors={}
  local downloaded
  for _,id in ipairs(order(selection,preferred)) do
   local n=0;local h=sha.sha256()
   out=assert(io.open(zip,"wb"))
   local phase="update download "..id
   if progress then progress(phase,0,m.size)end
   local good,why=pcall(function()
    fetch(channels[id].base..m.file,function(chunk)
     if chunk then n=n+#chunk;assert(n<=m.size,"download exceeds manifest");assert(out:write(chunk));h(chunk);if progress then progress(phase,n,m.size)end end
     return 1
    end)
    assert(n==m.size and h()==m.sha256,"download SHA-256/size mismatch")
   end)
   local closed,closeerr=out:close();out=nil;assert(closed,closeerr)
   if good then downloaded=id;break end
   errors[#errors+1]=failure(id,why)
   assert(os.remove(zip),"cannot remove incomplete download")
  end
  assert(downloaded,table.concat(errors,"\n"))
  if progress then progress("save")end
  syncfile(zip)
  local files=M.extract(zip,stage,m.version,progress)
  return {paths=paths,tx=tx,stage=stage,version=m.version,files=files,source=downloaded}
 end,debug.traceback)
 if out then out:close() end
 if not ok then remove(tx);error(plan,0) end
 return plan
end
function M.hasRollback(paths)
 local p=paths.work.."/previous"
 if mode(p)~="directory" then return false end
 for _,n in ipairs(names) do if mode(p.."/"..n)~="directory" then return false end end
 return true
end
function M.apply(plan)
 local paths,stage=plan.paths,plan.stage
 assert(not mode(paths.work.."/transaction"),"unfinished update transaction: inspect "..paths.work)
 guard(stage)
 if plan.files then
  checktree(stage,plan.version)
  for _,f in ipairs(plan.files) do local h,n=digest(stage.."/"..f.path);assert(h==f.sha and n==f.size,"staged update changed") end
 end
 local txn=paths.work.."/transaction";mkdir(txn)
 local previous=paths.work.."/previous"
 local records={}
 local retired,published
 local ok,err=xpcall(function()
  for _,n in ipairs(names) do
   local src=stage.."/"..n;local dst=paths.root.."/"..n
   guard(src);guard(dst)
   assert(mode(src)=="directory" and mode(dst)=="directory","missing module: "..n)
  end
  -- Journal and previous code remain on disk if power is interrupted.
  write(txn.."/journal.txt",stage.."\n"..paths.root.."\n");syncfile(txn.."/journal.txt")
  for _,n in ipairs(names) do
   local rec={name=n};records[#records+1]=rec
   assert(os.rename(paths.root.."/"..n,txn.."/"..n));rec.saved=true
   assert(os.rename(stage.."/"..n,paths.root.."/"..n));rec.installed=true
  end
  -- Rotate only after all three swaps. If publishing fails, restore
  -- the old rollback directory before reversing the file moves.
  if mode(previous) then
   guard(previous);assert(mode(previous)=="directory","unsafe previous backup")
   local dest=paths.work.."/retired-"..nonce()
   assert(os.rename(previous,dest),"could not rotate previous backup");retired=dest
  end
  assert(os.rename(txn,previous),"could not publish rollback");published=true
 end,debug.traceback)
 if not ok then
  local restored=true
  if published and not os.rename(previous,txn) then restored=false end
  if retired and not os.rename(retired,previous) then restored=false end
  for i=#records,1,-1 do
   local rec=records[i];local n=rec.name
   if rec.installed and not os.rename(paths.root.."/"..n,stage.."/"..n) then restored=false end
   if rec.saved and not os.rename(txn.."/"..n,paths.root.."/"..n) then restored=false end
  end
  if restored then remove(txn) end
  error(err..(restored and "\nOriginal modules restored." or "\nRecover modules from "..txn),0)
 end
 if retired then pcall(remove,retired) end
 if plan.tx then pcall(remove,plan.tx) end
 return plan.version or "rollback"
end
function M.rollbackPlan(paths)
 assert(M.hasRollback(paths),"no previous Suite")
 return {paths=paths,stage=paths.work.."/previous",version="rollback"}
end
function M.discard(plan) if plan.tx then guard(plan.tx);remove(plan.tx) end end
function M.schedule(plan)
 require("readerxshutdown").schedule(function()
  local ok,result=pcall(M.apply,plan)
  local report=plan.paths.work.."/last-update.txt"
  local wrote=pcall(function()
   write(report,(ok and "OK\n" or "ERROR\n")..tostring(result).."\n"..(ok and plan.source and (M.channelLabel(plan.source).."\n") or ""))
   syncfile(report)
  end)
  if not ok or not wrote then require("logger").err("ReaderX Suite update:",result) end
 end)
end
function M.report(paths)
 local p=paths.work.."/last-update.txt"
 if mode(p)=="file" then return read(p,8192) end
end
return M
