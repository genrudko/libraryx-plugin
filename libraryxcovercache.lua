-- Shared, bounded cache of final-sized thumbnails. Never stores original
-- full-size images. Cache files are disposable and separate from the catalog.
local BB=require("ffi/blitbuffer")
local lfs=require("libs/libkoreader-lfs")
local Device=require("device")
local DataStorage=require("datastorage")
local DocSettings=require("docsettings")
local sha=require("ffi/sha2").sha256
local Debug=require("libraryxdebug")
local C={RAM_LIMIT=12*1024*1024,RAM_COUNT=128,SHARD_LIMIT=2*1024*1024,SHARD_COUNT=64}
local ram,bytes,tick={},0,0
local root
local stats={ram=0,disk=0,miss=0,generated=0,negative=0}
local function stamp(a)
    return a and table.concat({a.size or 0,a.modification or 0,a.change or 0},":") or "-"
end
local function cacheRoot()
    if not root then root=DataStorage:getDataDir().."/cache/libraryx-covers-v1" end
    return root
end
local function mkdir(path)
    return lfs.attributes(path,"mode")=="directory" or lfs.mkdir(path)
end
function C.request(path,w,h)
    if not path or w<1 or h<1 then return nil end
    local a=lfs.attributes(path)
    if not a or a.mode~="file" then return nil end
    local custom=DocSettings:findCustomCoverFile(path)
    local ca=custom and lfs.attributes(custom)
    if not ca or ca.mode~="file" then custom=nil;ca=nil end
    local typ=Device:hasColorScreen() and BB.TYPE_BBRGB24 or BB.TYPE_BB8
    local key=sha(table.concat({"LXCV1",path,stamp(a),custom or "",stamp(ca),w,h,typ,
        G_reader_settings:isTrue("legacy_image_scaling") and "legacy" or "mupdf"},"\0"))
    return {path=path,custom=custom,size=a.size,mtime=a.modification,w=w,h=h,typ=typ,key=key}
end
local function filePath(req)
    return cacheRoot().."/"..string.format("%02x",tonumber(req.key:sub(1,2),16)%64).."/"..req.key..".thumb"
end
local function drop(k)
    local v=ram[k]
    if v then bytes=bytes-#(v.data or "");ram[k]=nil end
end
local function remember(req,v)
    drop(req.key)
    tick=tick+1;v.tick=tick;ram[req.key]=v;bytes=bytes+#(v.data or "")
    local n=0;for _ in pairs(ram) do n=n+1 end
    while bytes>C.RAM_LIMIT or n>C.RAM_COUNT do
        local oldest,age
        for k,r in pairs(ram) do if not age or r.tick<age then oldest,age=k,r.tick end end
        drop(oldest);n=n-1
    end
    return v
end
local function validate(req,v)
    if v.empty then return true end
    local bpp=req.typ==BB.TYPE_BB8 and 1 or 3
    return v.typ==req.typ and v.w>0 and v.h>0 and v.w<=req.w and v.h<=req.h
        and v.stride==v.w*bpp and #v.data==v.stride*v.h and #v.data<=C.SHARD_LIMIT-128
end
local function readDisk(req)
    local f=io.open(filePath(req),"rb")
    if not f then return nil end
    local header=f:read(128)
    local v
    if header then
        local w,h,typ,stride,n=header:match("^LXCV1 (%d+) (%d+) (%d+) (%d+) (%d+)\n")
        w,h,typ,stride,n=tonumber(w),tonumber(h),tonumber(typ),tonumber(stride),tonumber(n)
        if w==0 and h==0 and typ==0 and stride==0 and n==0 then
            if header=="LXCV1 0 0 0 0 0\n" then v={empty=true} end
        elseif w and h and typ and stride and n and n>0 and n<=C.SHARD_LIMIT-128 then
            local pos=header:find("\n",1,true)
            f:seek("set",pos)
            local data=f:read(n+1)
            if data and #data==n then
                local candidate={w=w,h=h,typ=typ,stride=stride,data=data}
                if validate(req,candidate) then v=candidate end
            end
        end
    end
    f:close()
    return v
end
function C.lookup(req)
    if not req then return nil end
    local v=ram[req.key]
    if v then
        tick=tick+1;v.tick=tick;stats.ram=stats.ram+1;return v
    end
    v=readDisk(req)
    if v then stats.disk=stats.disk+1;return remember(req,v) end
    stats.miss=stats.miss+1
end
function C.image(v)
    if not v or v.empty then return nil end
    -- Independent buffer owned by the surface's ImageWidget. Cache eviction
    -- cannot invalidate a live screen, nor can a widget free cached pixels.
    return BB.fromstring(v.w,v.h,v.typ,v.data,v.stride)
end
function C.prepare()
    return mkdir(DataStorage:getDataDir().."/cache") and mkdir(cacheRoot())
end
local function writeDisk(req,v)
    if not validate(req,v) or not C.prepare() then return false end
    local path=filePath(req)
    local dir=path:match("^(.*)/[^/]+$")
    if not mkdir(dir) then return false end
    local data=v.empty and "" or v.data
    local header=v.empty and "LXCV1 0 0 0 0 0\n"
        or string.format("LXCV1 %d %d %d %d %d\n",v.w,v.h,v.typ,v.stride,#data)
    local need=#header+#data
    local existing=readDisk(req)
    if existing then return true end
    -- Per-shard quotas impose a hard logical bound across 64 directories.
    -- Only the writer touches these files; no timestamps written on hits.
    local files,total={},0
    local ok,iter,obj=pcall(lfs.dir,dir)
    if not ok then return false end
    for name in iter,obj do
        local f=dir.."/"..name
        if name:match("^[0-9a-f]+%.tmp$") then os.remove(f)
        elseif name:match("^[0-9a-f]+%.thumb$") then
            local a=lfs.attributes(f)
            if a and a.mode=="file" then
                if f==path then os.remove(f)
                else files[#files+1]={path=f,size=a.size,mtime=a.modification};total=total+a.size end
            end
        end
    end
    table.sort(files,function(a,b) if a.mtime==b.mtime then return a.path<b.path end;return a.mtime<b.mtime end)
    local n=#files
    for _,f in ipairs(files) do
        if total+need<=C.SHARD_LIMIT and n<C.SHARD_COUNT then break end
        if os.remove(f.path) then total=total-f.size;n=n-1 end
    end
    if total+need>C.SHARD_LIMIT or n>=C.SHARD_COUNT then return false end
    local tmp=path:gsub("%.thumb$",".tmp")
    local f=io.open(tmp,"wb")
    if not f then return false end
    local wrote=f:write(header,data)
    local closed=f:close()
    if wrote and closed and os.rename(tmp,path) then return true end
    os.remove(tmp)
    return false
end
local function source(req)
    local manager=package.loaded.bookinfomanager
    if not req.custom and manager then
        local ok,hit=pcall(manager.getBookInfo,manager,req.path,true)
        if ok and hit then
            local fresh=tonumber(hit.filemtime)==req.mtime and tonumber(hit.filesize)==req.size
            if fresh and hit.cover_bb then
                local valid=true
                if manager.isCachedCoverInvalid then
                    local good,invalid=pcall(manager.isCachedCoverInvalid,hit,{max_cover_w=req.w,max_cover_h=req.h})
                    valid=good and not invalid
                end
                if valid then return hit.cover_bb,true end
            end
            if hit.cover_bb then hit.cover_bb:free() end
            if fresh and hit.cover_fetched and not hit.has_cover and not hit.unsupported then return nil,true end
        end
    end
    local registry=require("document/documentregistry")
    local doc=registry:openDocument(req.custom or req.path)
    if not doc then return nil,false end
    local ok,img=pcall(function()
        if doc.loadDocument and not doc:loadDocument(false) then error("cover document not loaded") end
        return doc:getCoverPageImage()
    end)
    pcall(doc.close,doc)
    if not ok then return nil,false end
    return img,true
end
function C.generate(req)
    -- Only stable fingerprints may be persisted. No failed-open negative cache.
    local latest=C.request(req.path,req.w,req.h)
    if not latest or latest.key~=req.key then return nil end
    local img,loaded=source(req)
    if not img then return loaded and {empty=true} or nil end
    local normalized
    local ok,v=pcall(function()
        local w,h=img:getWidth(),img:getHeight()
        assert(w>0 and h>0)
        local factor=math.min(req.w/w,req.h/h)
        w,h=math.max(1,math.floor(w*factor)),math.max(1,math.floor(h*factor))
        img=require("ui/renderimage"):scaleBlitBuffer(img,w,h,true)
        normalized=BB.new(w,h,req.typ)
        normalized:blitFrom(img,0,0,0,0,w,h)
        return {w=w,h=h,typ=req.typ,stride=tonumber(normalized.stride),data=BB.tostring(normalized)}
    end)
    if normalized then normalized:free() end
    if img then img:free() end
    if not ok then Debug.log("thumbnail generation error",tostring(v));return nil end
    if not validate(req,v) then return nil end
    latest=C.request(req.path,req.w,req.h)
    if not latest or latest.key~=req.key then return nil end
    return v
end
function C.fill(req,persist)
    local v=C.generate(req)
    if not v then return nil end
    stats.generated=stats.generated+1
    if v.empty then stats.negative=stats.negative+1 end
    if persist then writeDisk(req,v) end
    return remember(req,v)
end
function C.write(req)
    -- Called by isolated worker; do not populate parent's RAM from child.
    local v=readDisk(req) or C.generate(req)
    if v then return writeDisk(req,v) end
end
function C.stats()
    local t={bytes=bytes,entries=0}
    for _ in pairs(ram) do t.entries=t.entries+1 end
    for k,v in pairs(stats) do t[k]=v end
    return t
end
function C.clearMemory()
    ram={};bytes=0
end
return C
