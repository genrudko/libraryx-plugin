local DocumentRegistry = require("document/documentregistry")
local lfs = require("libs/libkoreader-lfs")
local Indexer = require("indexer")
local LibraryRepo = require("libraryrepo")
local ScanPlan = require("scanplan")

local Scanner = {}
Scanner.__index = Scanner

local function join(dir, name)
    if dir:sub(-1) == "/" then return dir .. name end
    return dir .. "/" .. name
end

local function walk(root, on_file, should_cancel, opts)
    local function visit(dir)
        if should_cancel and should_cancel() then
            return false
        end
        if opts.respect_nomedia and lfs.attributes(join(dir,".nomedia")) then return true end
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then
            return nil, iter
        end
        for name in iter, state do
            if name ~= "." and name ~= ".." and (opts.include_hidden or name:sub(1,1)~=".") then
                if should_cancel and should_cancel() then
                    return false
                end
                local path = join(dir, name)
                local attrs = lfs.attributes(path)
                local symlink=lfs.symlinkattributes and lfs.symlinkattributes(path,"mode")
                if attrs and symlink~="link" then
                    if attrs.mode == "directory" then
                        local child_ok, child_err = visit(path)
                        if child_ok == nil then return nil, child_err end
                        if child_ok == false then return false end
                    elseif attrs.mode == "file" then
                        on_file(path, attrs)
                    end
                end
            end
        end
        return true
    end
    return visit(root)
end

function Scanner.new(ui, repo, indexer)
    repo = repo or LibraryRepo.new()
    return setmetatable({
        ui = assert(ui),
        repo = repo,
        indexer = indexer or Indexer.new(ui, repo),
    }, Scanner)
end

function Scanner:scanRoot(root_path, opts)
    opts = opts or {}
    local attrs = lfs.attributes(root_path)
    assert(attrs and attrs.mode == "directory", "scan root is not a directory: " .. tostring(root_path))

    local started_at = os.time()
    local token = self.repo:startScan(root_path, started_at)
    local stats = ScanPlan.newStats()
    local required_metadata_version = Indexer.METADATA_VERSION or 1

    -- Preserve work from the previous partial metadata rebuild. Rows that
    -- already contain meaningful extracted metadata can be trusted and are
    -- stamped once with the current extractor version.
    if self.repo.adoptExistingRealMetadata then
        self.repo:adoptExistingRealMetadata(required_metadata_version)
    end

    -- Load all fingerprints in one SQLite query. Normal incremental updates
    -- then only do filesystem stat calls + Lua table lookups.
    local fingerprints = self.repo.getFingerprintMap
        and self.repo:getFingerprintMap(root_path) or {}

    local excluded={}
    for ext in tostring(opts.exclude_extensions or ""):lower():gmatch("[^%s,;]+") do excluded[ext:gsub("^%.","")]=true end
    local core={zip=true,rar=true,fbz=true,fb2=true,fb3=true,epub=true,epub3=true,prc=true,pdb=true,mobi=true,azw=true,azw3=true}
    local batching=self.repo.beginScanBatch and self.repo.endScanBatch
    local batch_size=64
    local pending=0
    local function flush(commit)
        if batching and self.repo.scan_batch then self.repo:endScanBatch(commit);pending=0 end
    end
    local function start()
        if batching and not self.repo.scan_batch then self.repo:beginScanBatch() end
    end
    local function process(path, file_attrs)
        stats.visited = stats.visited + 1
        local ext=path:lower():match("%.([^./]+)$")
        local skip=false
        for suffix in pairs(excluded) do if path:lower():sub(-#suffix-1)=="."..suffix then skip=true;break end end
        if skip or not ext or (not core[ext] and not opts.simple_types) or (file_attrs.size or 0)<=0 or not DocumentRegistry:hasProvider(path) then
            stats.unsupported = stats.unsupported + 1
            return
        end

        local fingerprint
        if not opts.force_reindex then
            fingerprint=fingerprints[path] or (not self.repo.getFingerprintMap and self.repo:getFingerprint(path))
        end
        local signature,custom_path
        if self.indexer.metadataSignature then signature,custom_path=self.indexer:metadataSignature(path) end
        local metadata_current = fingerprint
            and (tonumber(fingerprint.metadata_version) or 0) >= required_metadata_version
            and (not self.indexer.metadataSignature or fingerprint.signature==signature)
        start()
        if metadata_current and ScanPlan.sameFingerprint(fingerprint, file_attrs) then
            self.repo:touchUnchanged(
                path, file_attrs, token, started_at, self.indexer:readState(path))
            stats.unchanged = stats.unchanged + 1
        else
            local ok, result, detail = pcall(self.indexer.indexFile, self.indexer,
                path, token, started_at,file_attrs,signature,custom_path)
            if ok and result then
                stats.indexed = stats.indexed + 1
                if type(detail)=="table" and detail.extraction_error then
                    stats.metadata_fallback=stats.metadata_fallback+1
                    if opts.on_metadata_fallback then opts.on_metadata_fallback(path,detail.extraction_error) end
                end
            else
                stats.errors = stats.errors + 1
                if opts.on_error then
                    opts.on_error(path, ok and "index failed" or result)
                end
            end
        end

        pending=pending+1
        if pending>=batch_size then flush(true) end
        if opts.on_progress then
            -- UI may yield or query the index. Commit before the actual
            -- progress dialog, not on every file.
            opts.on_progress(stats,path,function() flush(true) end)
        end
    end
    local ok,walk_ok,walk_err=pcall(walk,root_path,process,opts.should_cancel,opts)
    if not ok then flush(false);error(walk_ok) end
    flush(true)

    if walk_ok == false then
        stats.cancelled = true
        return stats
    end
    if walk_ok == nil then
        stats.errors = stats.errors + 1
        if opts.on_error then opts.on_error(root_path, walk_err) end
        return stats
    end

    if stats.errors==0 then self.repo:finishScan(root_path, token, os.time()) end
    if self.repo.setMetadataVersion then
        self.repo:setMetadataVersion(required_metadata_version)
    end
    return stats
end

return Scanner
