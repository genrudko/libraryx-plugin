-- Opt-in diagnostic build: measure actual device scanning without changing
-- indexing semantics or storing book titles/paths in the profile.
local time=require("ui/time")
local DataStorage=require("datastorage")
local Profile={}
Profile.__index=Profile
local function clock() return time.to_number(time.now()) end
local function count(t,key) t[key]=(t[key] or 0)+1 end
local function safeError(v)
    local s=tostring(v or "unknown")
    if s:find("libarchive",1,true) or s:find("loadlib",1,true) or s:find("shared object",1,true) then return "libarchive load/API failure" end
    if s:find("ambiguous",1,true) then return "ambiguous archive" end
    if s:find("entry limit",1,true) then return "archive entry limit" end
    if s:find("metadata member missing",1,true) then return "FB2 member missing" end
    if s:find("archive open failed",1,true) then return "archive open failed" end
    if s:find("archive header read failed",1,true) then return "archive header read failed" end
    if s:find("archive read failed",1,true) then return "archive read failed" end
    if s:find("encoding",1,true) then return "XML encoding error" end
    if s:find("native-only",1,true) then return "native-only format" end
    if s:find("DTD",1,true) then return "XML DTD/declaration" end
    if s:find("limit",1,true) then return "XML/resource limit" end
    return "other extraction error"
end
function Profile.new(scanner)
    local p=setmetatable({scanner=scanner,phases={},reasons={},formats={},missing={},routes={},undo={},started=clock(),last=0},Profile)
    p.path=DataStorage:getSettingsDir().."/libraryx-scan-profile.txt"
    p.file=io.open(p.path,"w")
    if not p.file then return nil end
    local device=require("device")
    p.file:write("LibraryX beta.5 FB2 performance diagnostic\n",
        "date=",os.date("%Y-%m-%d %H:%M:%S"),"\n",
        "device=",tostring(device.model),"\n",
        "arch=",tostring(jit and jit.arch),"\n",
        "WAL_capability=",tostring(device:canUseWAL()),"\n")
    p.file:flush()
    return p
end
function Profile:add(label,elapsed)
    local s=self.phases[label] or {calls=0,seconds=0,max=0}
    self.phases[label]=s
    s.calls=s.calls+1;s.seconds=s.seconds+elapsed;s.max=math.max(s.max,elapsed)
end
function Profile:wrap(obj,key,label,observe)
    if not obj or type(obj[key])~="function" then return end
    local old=obj[key]
    local raw=rawget(obj,key)
    self.undo[#self.undo+1]=function() obj[key]=raw end
    obj[key]=function(...)
        local name=type(label)=="function" and label(...) or label
        local t=clock()
        local ok,a,b,c,d=pcall(old,...)
        self:add(name,clock()-t)
        if observe then observe(ok,a,b,c,d,...) end
        if not ok then error(a,0) end
        return a,b,c,d
    end
end
function Profile:attach()
    local scanner=self.scanner
    local i,r=scanner.indexer,scanner.repo
    local M=require("libraryxmetadata")
    self:wrap(M,"read","rich_extract",function(ok,rich,err,_,_,path)
        local ext=tostring(path):lower():match("%.([^./]+)$") or "unknown"
        count(self.formats,ext)
        if not ok or not rich then count(self.reasons,safeError(ok and err or rich));return end
        count(self.routes,"rich_"..tostring(rich.source))
        if not rich.title then count(self.missing,"title") end
        if not rich.authors or #rich.authors==0 then count(self.missing,"authors") end
        if not rich.language then count(self.missing,"language") end
        if not rich.genres or #rich.genres==0 then count(self.missing,"genres") end
        if not rich.description then count(self.missing,"annotation") end
        if not rich.series or #rich.series==0 then count(self.missing,"series") end
    end)
    self:wrap(i,"indexFile","index_total")
    self:wrap(i,"readState","history_sidecar")
    self:wrap(i,"metadataSignature","custom_signature")
    self:wrap(i.ui.bookinfo,"getDocProps",function(_,_,_,no_open)
        return no_open and "native_cache_lookup" or "native_metadata_request"
    end)
    self:wrap(require("document/documentregistry"),"openDocument","native_document_open")
    for key,label in pairs({startScan="scan_begin",getFingerprintMap="fingerprints",beginScanBatch="db_begin_batch",
        endScanBatch="db_end_batch",upsertBook="db_upsert",touchUnchanged="db_touch",finishScan="db_finish"}) do
        self:wrap(r,key,label)
    end
end
function Profile:report(stats,force)
    if not self.file then return end
    stats=stats or {}
    local processed=(stats.indexed or 0)+(stats.unchanged or 0)+(stats.errors or 0)
    local now=clock()
    if not force and (processed<self.last+10 or now-(self.last_report or self.started)<1) then return end
    self.last=processed;self.last_report=now
    local f=self.file
    f:write(string.format("\n%s elapsed=%.3fs visited=%d indexed=%d unchanged=%d errors=%d fallback=%d\n",
        force and "FINAL" or "CHECKPOINT",clock()-self.started,stats.visited or 0,stats.indexed or 0,stats.unchanged or 0,stats.errors or 0,stats.metadata_fallback or 0))
    local names={};for k in pairs(self.phases) do names[#names+1]=k end;table.sort(names)
    for _,k in ipairs(names) do local v=self.phases[k];f:write(string.format("phase %s calls=%d total=%.3fs max=%.3fs\n",k,v.calls,v.seconds,v.max)) end
    for _,pair in ipairs{{"format",self.formats},{"route",self.routes},{"missing",self.missing},{"reason",self.reasons}} do
        local keys={};for k in pairs(pair[2]) do keys[#keys+1]=k end;table.sort(keys)
        for _,k in ipairs(keys) do f:write(pair[1]," ",k,"=",pair[2][k],"\n") end
    end
    f:flush()
end
function Profile:close(stats)
    for j=#self.undo,1,-1 do self.undo[j]() end
    self.undo={}
    self:report(stats,true)
    if self.file then self.file:close();self.file=nil end
end
return Profile
