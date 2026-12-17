-- Local settings/font/plugin backup. No shell, no archive extraction to
-- attacker-controlled paths, no execution of archived Lua during validation.
local lfs=require("libs/libkoreader-lfs")
local ffi=require("ffi")
local sha=require("ffi/sha2")
local json=require("json")
local Archive=require("ffi/archiver")
local lib=ffi.loadlib("archive","13")
require("ffi/posix_h")
pcall(ffi.cdef,"int chmod(const char *path, unsigned int mode);")
local M={}
local MAX=2*1024*1024*1024
local ONE=512*1024*1024
local plugins={["readerx.koplugin"]=true,["libraryx.koplugin"]=true,["deluxe-sync.koplugin"]=true}
local function mode(p) return lfs.symlinkattributes(p,"mode") end
local function abs(p)
    assert(type(p)=="string" and p~="","missing directory")
    if p:sub(1,1)~="/" then p=lfs.currentdir().."/"..p end
    local parts={}
    for s in p:gmatch("[^/]+") do assert(s~="..","unsafe directory");if s~="." then parts[#parts+1]=s end end
    return "/"..table.concat(parts,"/")
end
local function parent(p) return assert(p:match("^(.*)/[^/]+$")) end
local function mkdir(p)
    if p=="" or p=="/" then return end
    local m=mode(p)
    if m then assert(m=="directory","not a safe directory: "..p);return end
    mkdir(parent(p));assert(lfs.mkdir(p))
end
local function guard(p)
    local q=p
    while q~="" and q~="/" do
        assert(mode(q)~="link","symlink not allowed: "..q)
        q=parent(q)
    end
end
local function unique()
    local f=assert(io.open("/dev/urandom","rb"))
    local b=assert(f:read(12));f:close()
    return os.date("!%Y%m%d-%H%M%S").."-"..(b:gsub(".",function(c)return string.format("%02x",c:byte()) end))
end
local function rootfile(p)
    return p=="history.lua" or p=="history.lua.old" or p=="defaults.custom.lua" or p=="defaults.custom.lua.old"
        or p:match("^settings%.[%w_-]+%.lua$") or p:match("^settings%.[%w_-]+%.lua%.old$")
end
local function allowed(name)
    if type(name)~="string" or #name>1024 or name:find("[%z\\%c]") or name:find("//",1,true) then return false end
    local scope,rel=name:match("^([a-z]+)/(.+)$")
    if not scope then return false end
    for part in rel:gmatch("[^/]+") do if part=="." or part==".." then return false end end
    if rel:sub(-1)=="/" then return false end
    local top,rest=rel:match("^([^/]+)/(.+)$")
    if scope=="data" then
        local src,book,extension,inside=rel:match("^%.libraryx%-remote/(%x+)/(%x+)/book%.?([a-z0-9.]*)%.sdr/(.+)$")
        if src and #src==32 and #book==64 and inside and inside~="" then return true end
        if rootfile(rel) or (top and ({settings=true,styletweaks=true,patches=true,docsettings=true,hashdocsettings=true,history=true,fonts=true})[top]) then return true end
        local plugin=rel:match("^plugins/([^/]+)/.+$")
        if plugin and plugins[plugin] then return true end
        local cfg=rel:match("^data/([^/]+)$")
        return cfg and (cfg:match("%.css$") or cfg:match("%.ini$"))
    elseif scope=="package" then
        if top=="fonts" then return true end
        local cfg=rel:match("^data/([^/]+)$")
        if cfg and (cfg:match("%.css$") or cfg:match("%.ini$")) then return true end
        local plugin=rel:match("^plugins/([^/]+)/.+$")
        return plugin and plugins[plugin]
    elseif scope=="userfonts" or scope=="linkfonts" then return true
    elseif scope=="library" then
        for part in rel:gmatch("[^/]+") do if part:lower():match("%.sdr$") then return true end end
    end
    return false
end
function M.roots(library)
    local data=abs(require("datastorage"):getDataDir())
    local package=abs(lfs.currentdir())
    local kindle=require("device"):isKindle()
    local userfonts=kindle and "/mnt/us/fonts" or package.."/fonts/readerx-userfonts"
    local linkfonts=kindle and "/mnt/us/linkfonts/fonts" or package.."/fonts/readerx-linkfonts"
    local root=library and library.getLibraryRoot and library:getLibraryRoot()
    if type(root)=="string" and root~="" then root=abs(root) else root=nil end
    if root=="/" or (root and mode(root)~="directory") then root=nil end
    return {data=data,package=package,userfonts=userfonts,linkfonts=linkfonts,library=root}
end
function M.folder(roots)
    local p=roots.data.."/readerx-backups";guard(p);mkdir(p)
    pcall(ffi.C.chmod,p,448)
    return p
end
local function digest(path,progress)
    local f=assert(io.open(path,"rb"));local hash=sha.sha256();local size=0
    while true do local b=f:read(65536);if not b then break end;size=size+#b;assert(size<=ONE,"file too large");hash(b);if progress then progress(size) end end
    f:close();return hash(),size
end
local function walk(path,name,files,seen,total)
    guard(path)
    local a=lfs.symlinkattributes(path)
    if not a then return end
    if a.mode=="directory" then
        for e in lfs.dir(path) do
            if e~="." and e~=".." and not e:match("%.part$") and not e:match("%-shm$") and e~="__pycache__" and not e:find(".readerx-old-",1,true) then
                walk(path.."/"..e,name.."/"..e,files,seen,total)
            end
        end
    elseif a.mode=="file" then
        assert(allowed(name),"unsupported file: "..name)
        if seen[path] then return end
        seen[path]=true
        assert(#files<50000 and a.size<=ONE and total.bytes+a.size<=MAX,"backup exceeds limits")
        local hash,size=digest(path,total.progress and function(n) total.progress("scan",total.bytes+n,nil,#files) end);assert(size==a.size,"file changed: "..name)
        files[#files+1]={name=name,size=size,sha256=hash,path=path,executable=type(a.permissions)=="string" and a.permissions:sub(3,3)=="x"}
        total.bytes=total.bytes+size
        if total.progress then total.progress("scan",total.bytes,nil,#files) end
    else error("unsupported backup entry: "..path) end
end
local function sidecars(path,rel,roots,files,seen,total)
    if path==roots.data or path==roots.package or mode(path)~="directory" then return end
    for e in lfs.dir(path) do
        if e~="." and e~=".." then
            local child=path.."/"..e
            if mode(child)=="directory" then
                local name=rel=="" and e or rel.."/"..e
                if e:lower():match("%.sdr$") then walk(child,"library/"..name,files,seen,total)
                else sidecars(child,name,roots,files,seen,total) end
            end
        end
    end
end
function M.collect(roots,progress)
    local files,seen,total={},{},{bytes=0,progress=progress}
    if progress then progress("scan",0,nil,0) end
    for e in lfs.dir(roots.data) do if rootfile(e) then walk(roots.data.."/"..e,"data/"..e,files,seen,total) end end
    for _,e in ipairs{"settings","styletweaks","patches","docsettings","hashdocsettings","history"} do
        walk(roots.data.."/"..e,"data/"..e,files,seen,total)
    end
    walk(roots.package.."/fonts","package/fonts",files,seen,total)
    if roots.data~=roots.package then walk(roots.data.."/fonts","data/fonts",files,seen,total) end
    for p in pairs(plugins) do
        walk(roots.package.."/plugins/"..p,"package/plugins/"..p,files,seen,total)
        if roots.data~=roots.package then walk(roots.data.."/plugins/"..p,"data/plugins/"..p,files,seen,total) end
    end
    for _,scope in ipairs{"data","package"} do
        local d=roots[scope].."/data"
        if mode(d)=="directory" then for e in lfs.dir(d) do
            if e:match("%.css$") or e:match("%.ini$") then walk(d.."/"..e,scope.."/data/"..e,files,seen,total) end
        end end
    end
    if roots.userfonts and roots.userfonts~=roots.package.."/fonts/readerx-userfonts" then walk(roots.userfonts,"userfonts",files,seen,total) end
    if roots.linkfonts and roots.linkfonts~=roots.package.."/fonts/readerx-linkfonts" then walk(roots.linkfonts,"linkfonts",files,seen,total) end
    -- Remote cache bytes are never included; only native document metadata.
    local remote=roots.data.."/.libraryx-remote"
    if mode(remote)=="directory" then
        guard(remote)
        for src in lfs.dir(remote) do
            local p=remote.."/"..src
            if #src==32 and src:match("^%x+$") and mode(p)=="directory" then
                for id in lfs.dir(p) do
                    local d=p.."/"..id
                    if #id==64 and id:match("^%x+$") and mode(d)=="directory" then
                        for name in lfs.dir(d) do
                            if name:match("^book%.[a-z0-9.]*sdr$") and mode(d.."/"..name)=="directory" then
                                walk(d.."/"..name,"data/.libraryx-remote/"..src.."/"..id.."/"..name,files,seen,total)
                            end
                        end
                    end
                end
            end
        end
    end
    if roots.library then guard(roots.library);sidecars(roots.library,"",roots,files,seen,total) end
    table.sort(files,function(a,b)return a.name<b.name end)
    assert(#files>0,"empty backup")
    return files,total.bytes
end
-- Only small, known settings files; never books, indexes, code, queue or fonts.
local compact_files={
    ["settings.reader.lua"]=true,["settings.reader.lua.old"]=true,
    ["defaults.custom.lua"]=true,["defaults.custom.lua.old"]=true,
    ["settings/crossreader-visual-styles.lua"]=true,["settings/crossreader-visual-styles.lua.old"]=true,
    ["settings/profiles.lua"]=true,["settings/profiles.lua.old"]=true,
    ["settings/deluxe-sync/settings.lua"]=true,["settings/deluxe-sync/settings.lua.old"]=true,
}
local function compactAllowed(name)
    return compact_files[name:match("^data/(.+)$") or ""]==true
end
function M.collectCompact(roots,progress)
    local files,seen,total={},{},{bytes=0,progress=progress}
    if progress then progress("scan",0,nil,0) end
    for rel in pairs(compact_files) do
        local path=roots.data.."/"..rel
        guard(path)
        if mode(path) then
            assert(mode(path)=="file" and lfs.attributes(path,"size")<=32*1024*1024,"invalid compact source")
            walk(path,"data/"..rel,files,seen,total)
            assert(total.bytes<=32*1024*1024,"compact backup size limit")
        end
    end
    table.sort(files,function(a,b)return a.name<b.name end)
    assert(#files>0,"empty settings backup")
    return files,total.bytes
end
local function readEntry(r,size,out,progress)
    local hash=sha.sha256();local buf=ffi.new("uint8_t[65536]");local count=0
    while true do
        local n=tonumber(lib.archive_read_data(r.archive,buf,65536))
        assert(n>=0,"archive read/CRC failure")
        if n==0 then break end
        count=count+n;assert(count<=size,"archive entry overflow")
        local b=ffi.string(buf,n);hash(b)
        if out then assert(out:write(b)) end
        if progress then progress(count) end
    end
    assert(count==size,"archive entry truncated")
    return hash()
end
local function removeTree(path)
    if mode(path)=="directory" then
        for e in lfs.dir(path) do if e~="." and e~=".." then removeTree(path.."/"..e) end end
        assert(lfs.rmdir(path))
    elseif mode(path) then assert(os.remove(path)) end
end
function M.inspect(path,stage,progress)
    assert(mode(path)=="file","backup not a regular file")
    local r=Archive.Reader:new()
    local out
    local ok,result=xpcall(function()
        assert(r:open(path),r.err)
        local entry=assert(r:next(),"empty archive")
        assert(entry.path=="manifest.json" and entry.mode=="file" and entry.size<=16*1024*1024,"invalid manifest")
        local manifest=json.decode(assert(r:extractToMemory(entry.index)))
        assert(type(manifest)=="table" and manifest.schema==1 and type(manifest.files)=="table","unsupported backup")
        local map,seen,folded={},{},{};local total=0;local n=0
        for _,f in ipairs(manifest.files) do
            assert(allowed(f.name) and (manifest.compact~=true or compactAllowed(f.name)) and not folded[f.name:lower()] and type(f.size)=="number" and f.size>=0 and f.size%1==0 and f.size<=ONE
                and (f.executable==nil or type(f.executable)=="boolean")
                and type(f.sha256)=="string" and #f.sha256==64 and f.sha256:match("^[0-9a-f]+$"),"invalid manifest file")
            total=total+f.size;n=n+1;assert(total<=(manifest.compact==true and 32*1024*1024 or MAX) and n<=50000,"backup limit")
            map[f.name]=f;folded[f.name:lower()]=true
        end
        assert(n>0,"empty manifest")
        local checked,entries=0,0
        local phase=stage and "extract" or "inspect"
        if progress then progress(phase,0,total,0,n) end
        -- Manifest was consumed by extractToMemory. Continue at next header.
        for e in r:iterate(true) do
            local f=map[e.path]
            assert(f and not seen[e.path] and e.mode=="file" and e.size==f.size,"unexpected archive entry: "..tostring(e.path))
            seen[e.path]=true
            if stage then
                local dest=stage.."/"..e.path;guard(dest);mkdir(parent(dest))
                assert(not mode(dest),"duplicate staging path")
                out=assert(io.open(dest,"wb"))
            end
            local hash=readEntry(r,f.size,out,progress and function(count) progress(phase,checked+count,total,entries,n) end)
            if out then assert(out:close());out=nil end
            assert(hash==f.sha256,"SHA-256 mismatch: "..e.path)
            checked=checked+f.size;entries=entries+1
            if progress then progress(phase,checked,total,entries,n) end
        end
        assert(not r.err,r.err)
        for k in pairs(map) do assert(seen[k],"missing archive entry: "..k) end
        return manifest
    end,debug.traceback)
    if out then out:close() end
    r:close()
    if not ok then error(result,0) end
    return result
end
local function writeEntry(w,f,progress)
    local e=ffi.gc(lib.archive_entry_new(),lib.archive_entry_free)
    lib.archive_entry_set_pathname(e,f.name)
    lib.archive_entry_set_filetype(e,lib.AE_IFREG)
    lib.archive_entry_set_perm(e,f.executable and 448 or 384)
    lib.archive_entry_set_size(e,f.size)
    lib.archive_entry_set_mtime(e,os.time(),0)
    assert(lib.archive_write_header(w.archive,e)==lib.ARCHIVE_OK,"cannot write ZIP header")
    local input=assert(io.open(f.path,"rb"))
    local ok,err=pcall(function()
        local hash=sha.sha256();local size=0
        while true do
            local b=input:read(65536);if not b then break end
            size=size+#b;assert(size<=f.size,"source grew during backup: "..f.name)
            hash(b);assert(lib.archive_write_data(w.archive,b,#b)==#b,"short ZIP write")
            if progress then progress(size) end
        end
        assert(size==f.size and hash()==f.sha256,"source changed: "..f.name)
    end)
    input:close();assert(ok,err)
end
function M.create(roots,compact,progress)
    local folder=M.folder(roots)
    local files,total
    if compact then files,total=M.collectCompact(roots,progress) else files,total=M.collect(roots,progress) end
    local manifest={schema=1,created=os.date("!%Y-%m-%dT%H:%M:%SZ"),files={},compact=compact==true or nil}
    for _,f in ipairs(files) do manifest.files[#manifest.files+1]={name=f.name,size=f.size,sha256=f.sha256,executable=f.executable} end
    local name=(compact and "settings-" or "koreader-")..unique()..".zip";local path=folder.."/"..name;local tmp=path..".part"
    assert(not mode(path) and not mode(tmp),"backup name collision")
    local w=Archive.Writer:new()
    local ok,err=xpcall(function()
        assert(w:open(tmp,"zip"),w.err)
        assert(w:addFileFromMemory("manifest.json",json.encode(manifest)),w.err)
        local written,entries=0,0
        if progress then progress("compress",0,total,0,#files) end
        for _,f in ipairs(files) do
            writeEntry(w,f,progress and function(count) progress("compress",written+count,total,entries,#files) end)
            written=written+f.size;entries=entries+1
            if progress then progress("compress",written,total,entries,#files) end
        end
        assert(lib.archive_write_close(w.archive)==lib.ARCHIVE_OK,"ZIP close failed");w.archive=nil
        M.inspect(tmp,nil,progress)
        if progress then progress("save") end
        local fd=ffi.C.open(tmp,ffi.C.O_RDONLY);assert(fd>=0,"cannot sync backup")
        local rc=ffi.C.fsync(fd);ffi.C.close(fd);assert(rc==0,"backup sync failed")
        pcall(ffi.C.chmod,tmp,384)
        assert(not mode(path) and os.rename(tmp,path),"backup publication failed")
    end,debug.traceback)
    if not ok then w:close();os.remove(tmp);error(err,0) end
    return path,#files,total
end
function M.list(roots)
    local folder=M.folder(roots);local result={}
    for e in lfs.dir(folder) do if e:match("^koreader%-%d+%-%d+%-%x+%.zip$") and mode(folder.."/"..e)=="file" then result[#result+1]=e end end
    table.sort(result,function(a,b)return a>b end);return result
end
function M.listCompact(roots)
    local folder=M.folder(roots);local result={}
    for e in lfs.dir(folder) do if e:match("^settings%-%d+%-%d+%-%x+%.zip$") and mode(folder.."/"..e)=="file" then result[#result+1]=e end end
    table.sort(result,function(a,b)return a>b end);return result
end
function M.pruneCompact(roots,keep,protected)
    keep=math.max(1,math.min(10,math.floor(tonumber(keep) or 3)))
    local folder=M.folder(roots);local count=0
    for _,name in ipairs(M.listCompact(roots)) do
        local path=folder.."/"..name
        local ok,m=pcall(M.inspect,path)
        if ok and m.compact==true then
            count=count+1
            if count>keep and path~=protected then os.remove(path) end
        end
    end
end
function M.prepare(roots,name,portable,progress)
    local compact=type(name)=="string" and name:match("^settings%-%d+%-%d+%-%x+%.zip$")~=nil
    assert(compact or (type(name)=="string" and name:match("^koreader%-%d+%-%d+%-%x+%.zip$")),"invalid backup filename")
    local folder=M.folder(roots)
    local stage=folder.."/restore-"..unique();assert(not mode(stage));mkdir(stage)
    local ok,manifest=pcall(M.inspect,folder.."/"..name,stage,progress)
    if not ok then removeTree(stage);error(manifest,0) end
    if compact~=(manifest.compact==true) then removeTree(stage);error("backup type mismatch",0) end
    return {roots=roots,stage=stage,manifest=manifest,portable=portable==true}
end
function M.discard(plan) removeTree(plan.stage) end
-- Run only after Device:exit() saved settings. Per-file replacement,
-- verified stage, in-process rollback, persistent pre-restore ZIP.
function M.apply(plan)
    local stage,roots=plan.stage,plan.roots
    local applied,targets,obsolete={},{},{}
    local function target(f)
        local scope,rel=f.name:match("^([a-z]+)/(.+)$")
        return assert(roots[scope],"missing restore root: "..scope).."/"..rel
    end
    local ok,err=xpcall(function()
        local files={}
        local identity,local_identity
        if plan.portable then
            identity=require("readerxrestoreidentity")
            local_identity={}
        end
        local function readLocal(kind)
            if local_identity[kind] then return local_identity[kind] end
            local path=roots.data..(kind=="reader" and "/settings.reader.lua" or "/settings/deluxe-sync/settings.lua")
            local existed=false
            for _,p in ipairs{path,path..".old"} do
                guard(p)
                local m=mode(p)
                if m then
                    assert(m=="file","local identity settings not a regular file")
                    existed=true
                    local good,data=pcall(identity.read,p)
                    if good then local_identity[kind]=data;return data end
                end
            end
            assert(not existed,"cannot read receiving device identity; portable restore refused")
            local_identity[kind]={};return local_identity[kind]
        end
        -- Verify all archived bytes before even reading the staged settings.
        -- For a portable transfer, queue and installed Suite code stay local.
        for _,f in ipairs(plan.manifest.files) do
            local hash,size=digest(stage.."/"..f.name);assert(hash==f.sha256 and size==f.size,"staged data changed")
        end
        for _,f in ipairs(plan.manifest.files) do
            local kind=identity and identity.kind(f.name)
            local code=plan.portable and f.name:lower():match("^[a-z]+/plugins/")
            if kind~="queue" and not code then
                local dest=target(f);guard(dest)
                assert(not targets[dest],"duplicate restore destination")
                targets[dest]=true
                local m=mode(dest);assert(not m or m=="file","restore target not regular file")
                local entry=f
                if kind then
                    local data=identity.merge(kind,identity.read(stage.."/"..f.name),readLocal(kind))
                    local bytes=identity.encode(data)
                    assert(#bytes<=ONE,"portable settings exceed limit")
                    entry={name=f.name,size=#bytes,sha256=sha.sha256(bytes),executable=f.executable,replacement=bytes}
                end
                files[#files+1]=entry
            end
        end
        for _,f in ipairs(files) do
            local dest=target(f)
            if dest:match("%.sqlite3$") or dest:match("%.sqlite$") or dest:match("%.db$") then
                for _,suffix in ipairs{"-wal","-shm","-journal"} do
                    local companion=dest..suffix
                    if not targets[companion] and mode(companion) then
                        guard(companion);assert(mode(companion)=="file","unsafe SQLite companion")
                        obsolete[#obsolete+1]=companion
                    end
                end
            end
        end
        -- Safety backup of final on-disk state (after native flush).
        plan.safety=M.create(roots,plan.manifest.compact==true)
        for _,dest in ipairs(obsolete) do
            local old=dest..".readerx-old-"..stage:match("([^/]+)$")
            assert(not mode(old),"restore staging collision")
            local rec={dest=dest,old=old};applied[#applied+1]=rec
            assert(os.rename(dest,old));rec.saved=true
        end
        for _,f in ipairs(files) do
            local dest=target(f);mkdir(parent(dest))
            local old=dest..".readerx-old-"..stage:match("([^/]+)$")
            local new=old..".new"
            assert(not mode(old) and not mode(new),"restore staging collision")
            local rec={dest=dest,old=old,new=new};applied[#applied+1]=rec
            local input=not f.replacement and assert(io.open(stage.."/"..f.name,"rb")) or nil
            local output=assert(io.open(new,"wb"))
            local good,why=pcall(function()
                if f.replacement then assert(output:write(f.replacement))
                else while true do local b=input:read(65536);if not b then break end;assert(output:write(b)) end end
                assert(output:flush())
            end)
            if input then input:close() end
            local closed=output:close();assert(good and closed,why)
            pcall(ffi.C.chmod,new,f.executable and 448 or 384)
            local hash,size=digest(new);assert(hash==f.sha256 and size==f.size,"restore copy mismatch")
            local fd=ffi.C.open(new,ffi.C.O_RDONLY);assert(fd>=0)
            local rc=ffi.C.fsync(fd);ffi.C.close(fd);assert(rc==0)
            if mode(dest) then assert(os.rename(dest,old));rec.saved=true end
            assert(os.rename(new,dest));rec.installed=true
        end
    end,debug.traceback)
    if not ok then
        local failed=false
        for i=#applied,1,-1 do
            local r=applied[i]
            if r.installed and not os.remove(r.dest) then failed=true end
            if r.saved and not os.rename(r.old,r.dest) then failed=true end
            if r.new and mode(r.new) then os.remove(r.new) end
        end
        error(tostring(err)..(failed and "\nRollback incomplete; use safety archive." or "\nRollback completed."),0)
    end
    for _,r in ipairs(applied) do if r.saved then os.remove(r.old) end end
    removeTree(stage)
    return plan.safety
end
function M.schedule(plan)
    require("readerxshutdown").schedule(function()
        local ok,result=pcall(M.apply,plan)
        local f=io.open(M.folder(plan.roots).."/last-restore.txt","w")
        if f then f:write(ok and "OK\n" or "ERROR\n",tostring(result),"\n");f:close() end
        if not ok then require("logger").err("ReaderX restore:",result) end
    end)
end
return M
