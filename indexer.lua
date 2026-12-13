local BookList = require("ui/widget/booklist")
local DocumentRegistry = require("document/documentregistry")
local ReadHistory = require("readhistory")
local lfs = require("libs/libkoreader-lfs")
local Model = require("model")
local LibraryRepo = require("libraryrepo")

local Settings = require("libraryxsettings")
local Aliases = require("libraryxaliases")
local util = require("util")
local Indexer = {}
Indexer.__index = Indexer

local Metadata=require("libraryxmetadata")
local DocSettings=require("docsettings")
local METADATA_VERSION = 3
Indexer.METADATA_VERSION = METADATA_VERSION

local function fileSignature(path)
    local attrs=lfs.attributes(path)
    if not attrs then return "missing" end
    local stamp=tostring(attrs.size)..":"..tostring(attrs.modification)
    if attrs.size and attrs.size<=2*1024*1024 then
        local f=io.open(path,"rb")
        if f then
            local data=f:read(2*1024*1024);f:close()
            if data then stamp=stamp..":"..require("ffi/sha2").sha256(data) end
        end
    end
    return stamp
end

local function history_map()
    local out = {}
    for _, item in ipairs(ReadHistory.hist or {}) do
        if item.file then
            out[item.file] = item.time
        end
    end
    return out
end

function Indexer.new(ui, repo)
    local aliases
    local alias_signature=""
    if Settings.get("scan_aliases") then
        local path=Settings.get("aliases_path")
        if path=="" then path=require("datastorage"):getSettingsDir().."/aliases.utf8.txt" end
        local size=lfs.attributes(path,"size")
        alias_signature=path..":"..fileSignature(path)
        if size and size<=2097152 then
            local f=io.open(path,"rb")
            if f then aliases=Aliases.parse(f:read("*a"),util.stringLower);f:close() end
        end
    end
    return setmetatable({
        aliases=aliases,
        options_signature=tostring(Settings.get("author_nickname"))..":"..alias_signature,
        nickname=Settings.get("author_nickname"),
        ui = assert(ui),
        repo = repo or LibraryRepo.new(),
        history = history_map(),
    }, Indexer)
end

function Indexer:metadataSignature(path)
    local side=DocSettings:findCustomMetadataFile(path)
    return self.options_signature..":"..(side and (side..":"..fileSignature(side)) or "")
end

function Indexer:readState(path)
    local info = BookList.getBookInfo(path)
    return {
        status = BookList.getBookStatus(path),
        percent_finished = info and info.percent_finished or nil,
        last_read_at = self.history[path],
    }
end

function Indexer:indexFile(path, scan_token, scanned_at)
    if not DocumentRegistry:hasProvider(path) then
        return false, "unsupported"
    end
    local attrs = lfs.attributes(path)
    if not attrs or attrs.mode ~= "file" then
        return false, "missing"
    end

    local props = self.ui.bookinfo:getDocProps(path, nil, true)
    -- getDocProps(..., true) always returns an extended table; for never-opened
    -- books that may contain only display_title generated from the filename.
    -- That is not real metadata, so explicitly open the document for a
    -- metadata-only load when no meaningful document fields are cached.
    local has_real_metadata = props and (
        (props.title and props.title ~= "")
        or (props.authors and props.authors ~= "")
        or (props.series and props.series ~= "")
        or (props.language and props.language ~= "")
        or (props.keywords and props.keywords ~= "")
        or (props.description and props.description ~= "")
    )
    if not has_real_metadata then
        props = self.ui.bookinfo:getDocProps(path)
    end

    local read_state = self:readState(path)
    read_state.scan_token = scan_token
    read_state.metadata_version = METADATA_VERSION
    local book = Model.bookRecord(path, attrs, props, read_state, scanned_at or os.time())
    local custom_path=DocSettings:findCustomMetadataFile(path)
    local custom=custom_path and DocSettings.openSettingsFile(custom_path):readSetting("custom_props") or {}
    -- Apply explicit corrections even when coverbrowser returns stale cached props.
    for k,v in pairs(custom) do if k=="authors" then book.authors=Model.splitMultiValue(v)
        elseif k=="keywords" then book.genres=Model.splitMultiValue(v)
        elseif k=="series_index" then book.series_index=tonumber(v)
        elseif k=="title" or k=="series" or k=="language" or k=="description" then book[k]=v end end
    local ok,rich,err=pcall(Metadata.read,path)
    if not ok then err=tostring(rich);rich=nil end
    Metadata.merge(book,rich,{custom=custom,nickname=self.nickname})
    book.extraction_error=not rich and err~="native-only" and err or nil
    book.metadata_signature=self:metadataSignature(path)
    if custom.authors==nil then
        -- Compatibility with previously saved first-name-first aliases.
        if self.aliases and rich and #rich.authors==#book.authors then
            for i,a in ipairs(rich.authors) do
                local effective=book.authors[i]
                local key=Aliases.key(effective,util.stringLower)
                local alternate=(table.concat({a.first or "",a.middle or "",a.last or ""}," "):gsub("%s+"," "))
                local previous=self.aliases[Aliases.key(alternate,util.stringLower)]
                if not self.aliases[key] and previous then self.aliases[key]=previous end
            end
        end
        book.authors=Aliases.apply(book.authors,self.aliases,util.stringLower)
    end
    self.repo:upsertBook(book)
    return true, book
end

return Indexer
