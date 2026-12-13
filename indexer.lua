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
    return self.options_signature..":"..(side and (side..":"..fileSignature(side)) or ""),side
end

function Indexer:readState(path)
    local info = BookList.getBookInfo(path)
    return {
        status = info and info.been_opened and info.status or "new",
        percent_finished = info and info.percent_finished or nil,
        last_read_at = self.history[path],
    }
end

function Indexer:indexFile(path, scan_token, scanned_at, known_attrs, signature, custom_path)
    if not DocumentRegistry:hasProvider(path) then
        return false, "unsupported"
    end
    local attrs = known_attrs or lfs.attributes(path)
    if not attrs or attrs.mode ~= "file" then
        return false, "missing"
    end

    -- Rich metadata is authoritative for well-formed, unambiguous books.
    -- Incomplete or ambiguous input still uses the original native path.
    local ok,rich,err=pcall(Metadata.read,path)
    if not ok then err=tostring(rich);rich=nil end
    local props
    -- A missing FB2 genre is not an extraction failure. CREngine does not
    -- infer genres from the body; its uncached keywords in this case contain
    -- only the textual title-info date, if present. Keep the date attribute
    -- separately in rich metadata, and preserve cached/explicit corrections.
    local complete=rich and rich.title and #rich.authors>0 and rich.language and rich.description
        and (#rich.genres>0 or rich.source=="fb2")
    if complete and #rich.series>0 and #rich.genres>0 then
        props={title=rich.title,language=rich.language,description=rich.description,
            authors="",keywords="",series=rich.series[1].path,series_index=rich.series[1].number}
    else
        props=self.ui.bookinfo:getDocProps(path,nil,true)
        local has_real_metadata=props and (
            (props.title and props.title~="") or (props.authors and props.authors~="")
            or (props.series and props.series~="") or (props.language and props.language~="")
            or (props.keywords and props.keywords~="") or (props.description and props.description~=""))
        if not has_real_metadata then
            if complete and rich.source=="fb2" then
                -- No native cache; use the parsed FB2 description directly.
                -- Do not invent a genre. Retain the former native date
                -- keyword when no actual genre was present.
                props=props or {}
                if #rich.genres==0 then props.keywords=rich.date_text end
            else
                props=self.ui.bookinfo:getDocProps(path)
            end
        end
    end

    local read_state = self:readState(path)
    read_state.scan_token = scan_token
    read_state.metadata_version = METADATA_VERSION
    local book = Model.bookRecord(path, attrs, props, read_state, scanned_at or os.time())
    if not signature then signature,custom_path=self:metadataSignature(path) end
    local custom=custom_path and DocSettings.openSettingsFile(custom_path):readSetting("custom_props") or {}
    -- Apply explicit corrections even when coverbrowser returns stale cached props.
    for k,v in pairs(custom) do if k=="authors" then book.authors=Model.splitMultiValue(v)
        elseif k=="keywords" then book.genres=Model.splitMultiValue(v)
        elseif k=="series_index" then book.series_index=tonumber(v)
        elseif k=="title" or k=="series" or k=="language" or k=="description" then book[k]=v end end
    Metadata.merge(book,rich,{custom=custom,nickname=self.nickname})
    book.extraction_error=not rich and err~="native-only" and err or nil
    book.metadata_signature=signature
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
