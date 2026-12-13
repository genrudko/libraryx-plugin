local BookDetails = require("libraryxbookdetails")
local FileManager = require("apps/filemanager/filemanager")
local Screen = require("device").screen
local InfoMessage = require("ui/widget/infomessage")
local Choice = require("libraryxchoices")
local Popup = require("libraryxpopup")
local Filters = require("libraryxfilters")
local Catalog = require("libraryxcatalog")
local Metadata=require("libraryxmetadata")
local Nav = require("libraryxnav")
local ConfirmBox = require("ui/widget/confirmbox")
local lfs = require("libs/libkoreader-lfs")
local InputDialog = require("ui/widget/inputdialog")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local Lifecycle = require("libraryxlifecycle")
local util = require("util")
local ffiUtil = require("ffi/util")
local filemanagerutil = require("apps/filemanager/filemanagerutil")
local LibraryRepo = require("libraryrepo")
local Surface = require("libraryxsurface")
local AlReaderBookList = Surface:extend{kind="books"}
local AlReaderCatalogMenu = Surface:extend{kind="catalog"}
local Debug = require("libraryxdebug")
local L = require("libraryxi18n").t
local Settings = require("libraryxsettings")
local SettingsUI = require("libraryxsettingsui")
local Icons = require("libraryxmenuicons")

local LibraryUI = {}
LibraryUI.__index = LibraryUI

local SORT_KEY = "libraryx_sort_mode"
local SORT_REVERSE_KEY = "libraryx_sort_reverse"
local SERIES_SORT_KEY = "libraryx_series_sort_mode"
local SERIES_SORT_REVERSE_KEY = "libraryx_series_sort_reverse"
local SERIES_SORT_STATE_VERSION_KEY = "libraryx_series_sort_state_version"
local SERIES_SORT_STATE_VERSION = 2
local SORT_TITLE = "title"
local SORT_AUTHOR = "author"
local SORT_SERIES = "series"
local SORT_RECENT = "recent"
local SORT_ADDED = "added"
local SORT_FILEDATE = "filedate"
local SORT_SERIES_INDEX = "series_index"
local SORT_FILENAME="filename"
local SORT_SIZE="size"
local SORT_EXTENSION="extension"
local CATALOG_REVERSE_PREFIX = "libraryx_catalog_reverse_"
local TITLES_REVERSE_KEY = "libraryx_titles_reverse"


function LibraryUI.new(plugin, repo)
    return setmetatable({
        plugin = assert(plugin),
        repo = repo or LibraryRepo.new(),
        menus = {},
        filters = Settings.get("catalog_filters"),
    }, LibraryUI)
end

local function first_value(s)
    if not s or s == "" then return "" end
    return s:match("^[^\n]+") or s
end

local function collate(a, b)
    if a == b then return false end
    if Settings.get("cyrillic_first") then
        local function cyr(v) local n=tostring(v or ""):byte(1);return n==208 or n==209 end
        local ca,cb=cyr(a),cyr(b)
        if ca~=cb then return ca end
    end
    return ffiUtil.strcoll(a or "", b or "")
end

function LibraryUI:filtered(books,skip,scoped)
    if Settings.get("hide_duplicates") then
        local keep={}
        for _,b in ipairs(Filters.hideDuplicates(self.repo:listCatalogBooks(),util.stringLower)) do keep[b.id]=true end
        local visible={}
        for _,b in ipairs(books) do if keep[b.id] then visible[#visible+1]=b end end
        books=visible
    end
    local result=Filters.apply(books,self.filters,skip,os.time(),util.stringLower)
    local queries={}
    if self.root_query and self.root_query~="" then queries[#queries+1]=self.root_query end
    if scoped then
        for _,view in ipairs(self.menus) do
            local r=view.nav_route
            if not view.closed and r and r.kind~="root" and r.kind~="filters" and r.kind~="filter_values" and view.current_query and view.current_query~="" then queries[#queries+1]=view.current_query end
        end
    end
    for _,q in ipairs(queries) do
        local found={};local needle=util.stringLower(q)
        for _,book in ipairs(result) do
            if util.stringLower(self:bookSearchText(book)):find(needle,1,true) then found[#found+1]=book end
        end
        result=found
    end
    return result
end
function LibraryUI:catalogBooks(skip,scoped)
    return self:filtered(self.repo:listCatalogBooks(),skip,scoped)
end
function LibraryUI:unfilteredRoot()
    return not Filters.active(self.filters) and not self.root_query and not Settings.get("hide_duplicates")
end
function LibraryUI:rootCounts()
    if not self.counts then
        if self:unfilteredRoot() then self.counts=self.repo:catalogCounts()
        else
            local s=self:rootSummary()
            self.counts={books=s.books,authors=Filters.countKeys(s.authors)+(s.unknown_authors>0 and 1 or 0),series=Filters.countKeys(s.series),titles=Filters.countKeys(s.titles)}
        end
    end
    return self.counts
end
function LibraryUI:scopedSummary()
    if self:unfilteredRoot() then
        local scoped=false
        for _,view in ipairs(self.menus) do
            local r=view.nav_route
            if not view.closed and r and r.kind~="root" and r.kind~="filters" and r.kind~="filter_values" and view.current_query and view.current_query~="" then scoped=true;break end
        end
        if not scoped then return self:rootSummary() end
    end
    return Filters.summary(self:catalogBooks(nil,true))
end
function LibraryUI:rootSummary()
    if not self.summary then
        self.summary=self:unfilteredRoot() and self.repo:catalogSummary() or Filters.summary(self:catalogBooks())
    end
    return self.summary
end
function LibraryUI:refreshRoot()
    self.summary=nil;self.counts=nil
    local root=self.plugin.library_menu
    if root and not root.closed and UIManager:isWidgetShown(root) then
        if root.filter_list_config~=Settings.get("filter_list") then
            root.filter_list_config=Settings.get("filter_list")
            root.full_item_table=self:rootItems();root:switchItemTable(nil,root.full_item_table,1)
        else root:updateItems() end
    end
end
function LibraryUI:reloadNavigation()
    self:persistNavigation()
    Lifecycle.closeAll()
    self.menus={};self.summary=nil;self.counts=nil;self:restoreNavigation()
end
function LibraryUI:saveFilters()
    self.filters=Settings.set("catalog_filters",self.filters)
    self:refreshRoot()
    if self.filter_view and not self.filter_view.closed then self.filter_view:updateItems() end
end
function LibraryUI:clearFilters()
    self.filters={}
    self:saveFilters()
    self:returnToRoot()
end

function LibraryUI:persistNavigation()
    if self.restoring then return end
    local frames={}
    for _,view in ipairs(self.menus) do
        if not view.closed and view.nav_route then
            frames[#frames+1]={route=view.nav_route,query=view.current_query or "",page=view.page or 1,position=view.first or 1}
        end
    end
    if #frames>0 then
        local state=Nav.normalize{version=1,frames=frames}
        local signature={}
        for _,f in ipairs(state.frames) do
            local r=f.route
            local row={}
            for k,v in pairs(r) do row[#row+1]=tostring(k).."="..tostring(v) end
            table.sort(row)
            row[#row+1]=f.query;row[#row+1]=tostring(f.position);row[#row+1]=tostring(f.page)
            for _,v in ipairs(row) do signature[#signature+1]=#v..":"..v end
            signature[#signature+1]=";"
        end
        local sig=table.concat(signature)
        if self.nav_signature~=sig then Settings.set("navigation_state",state);self.nav_signature=sig end
    end
end
function LibraryUI:rememberMenu(menu,route)
    for i=#self.menus,1,-1 do
        if not UIManager:isWidgetShown(self.menus[i]) then table.remove(self.menus,i) end
    end
    menu.nav_route=route
    menu.onNavChange=function() self:persistNavigation() end
    menu.onNavBack=function() self:persistNavigation() end
    menu.onReadingStateChanged=function() self:refreshRoot() end
    self.menus[#self.menus+1]=menu
    self:persistNavigation()
    return menu
end
function LibraryUI:restoreNavigation()
    local state=Settings.get("navigation_state")
    self.restoring=true
    local first=state.frames[1]
    if first and first.query~="" then self.root_query=first.query end
    self:showRoot()
    for i,frame in ipairs(state.frames) do
        local r=frame.route
        if i>1 then
            local before=#self.menus
            local ok=pcall(function()
                if r.kind=="books" then self:showAllBooks()
                elseif r.kind=="authors" then self:showAuthors(r.letter)
                elseif r.kind=="author" then self:showAuthor({id=r.id,name=r.name})
                elseif r.kind=="author_series" then self:showAuthorSeries({id=r.id,name=r.name},r.series)
                elseif r.kind=="series" then self:showSeries(r.letter)
                elseif r.kind=="series_books" then self:openSeries(r.name,L("series").." / "..r.name)
                elseif r.kind=="titles" then self:showTitles(nil,r.letter)
                elseif r.kind=="folders" then self:showFolders()
                elseif r.kind=="folder" then self:showFolder(r.path)
                elseif r.kind=="recent" then self:showLast100()
                elseif r.kind=="random" then self:openRandomBook(r.path)
                elseif r.kind=="favorites" then self:showFavorites(r.slug)
                elseif r.kind=="filters" then self:showDataFilters()
                elseif r.kind=="filter_values" then self:showFilterValues(r.field,r.label)
                elseif r.kind=="goto_author" then self:showGotoAuthor({id=r.id,name=r.name})
                elseif r.kind=="goto_series" then self:showGotoSeries(r.name)
                elseif r.kind=="goto_folder" then self:showFolder(r.path,true)
                elseif r.kind=="goto_book" then
                    local b=self.repo:getBookDetails(r.id)
                    if b then self:showGoTo(b) end
                end
            end)
            if not ok or #self.menus<=before then break end
        end
        local view=self.menus[#self.menus]
        if not view or view.closed then break end
        if i>1 and frame.query~="" then view:applySearch(frame.query) end
        if view.gotoBlock and r.block then view:gotoBlock(r.block) end
        if view.g then view:onGotoPage(math.ceil(frame.position/view.g.capacity)) end
    end
    self.restoring=false
    self:persistNavigation()
end
function LibraryUI:setRootSearch(q,quiet)
    q=tostring(q or ""):gsub("^%s+",""):gsub("%s+$","")
    self.root_query=q~="" and q or nil
    self.summary=nil;self.counts=nil
    local root=self.plugin.library_menu
    if root and not root.closed then
        root.current_query=self.root_query
        root:updateItems()
    end
    if not quiet then self:persistNavigation() end
end

function LibraryUI:getSortMode()
    return G_reader_settings:readSetting(SORT_KEY) or SORT_TITLE
end

function LibraryUI:setSortMode(mode)
    G_reader_settings:saveSetting(SORT_KEY, mode)
end

function LibraryUI:getSortReverse()
    return G_reader_settings:isTrue(SORT_REVERSE_KEY)
end

function LibraryUI:setSortReverse(reverse)
    G_reader_settings:saveSetting(SORT_REVERSE_KEY, reverse == true)
end


function LibraryUI:ensureSeriesSortState()
    local version = tonumber(G_reader_settings:readSetting(SERIES_SORT_STATE_VERSION_KEY)) or 0
    if version < SERIES_SORT_STATE_VERSION then
        -- v2 fixes the old persisted reverse flag that made "normal" series
        -- order render as N..1 after the sorting implementation changed.
        G_reader_settings:saveSetting(SERIES_SORT_KEY, SORT_SERIES_INDEX)
        G_reader_settings:saveSetting(SERIES_SORT_REVERSE_KEY, false)
        G_reader_settings:saveSetting(SERIES_SORT_STATE_VERSION_KEY, SERIES_SORT_STATE_VERSION)
    end
end

function LibraryUI:getSeriesSortMode()
    self:ensureSeriesSortState()
    return G_reader_settings:readSetting(SERIES_SORT_KEY) or SORT_SERIES_INDEX
end

function LibraryUI:setSeriesSortMode(mode)
    self:ensureSeriesSortState()
    G_reader_settings:saveSetting(SERIES_SORT_KEY, mode)
end

function LibraryUI:getSeriesSortReverse()
    self:ensureSeriesSortState()
    return G_reader_settings:isTrue(SERIES_SORT_REVERSE_KEY)
end

function LibraryUI:setSeriesSortReverse(reverse)
    G_reader_settings:saveSetting(SERIES_SORT_REVERSE_KEY, reverse == true)
end

function LibraryUI:contextSort(key,default)
    if not key then return self:getSortMode(),self:getSortReverse() end
    local value=G_reader_settings:readSetting("libraryx_sort_context_"..key) or {}
    return value.mode or default or SORT_TITLE,value.reverse==true
end
function LibraryUI:setContextSort(key,mode,reverse)
    G_reader_settings:saveSetting("libraryx_sort_context_"..key,{mode=mode,reverse=reverse==true})
    G_reader_settings:flush()
end
function LibraryUI:sortLabel(mode)
    if mode==SORT_FILENAME then return L("sort_filename") end
    if mode==SORT_SIZE then return L("sort_size") end
    if mode==SORT_EXTENSION then return L("sort_extension") end
    if mode == SORT_AUTHOR then return L("sort_author") end
    if mode == SORT_SERIES then return L("sort_series") end
    if mode == SORT_ADDED then return L("sort_added") end
    if mode == SORT_FILEDATE then return L("sort_filedate") end
    if mode == SORT_RECENT then return L("sort_recent") end
    if mode == SORT_SERIES_INDEX then return L("sort_series_index") end
    return L("sort_title")
end

function LibraryUI:sortShortLabel(mode)
    if mode==SORT_FILENAME then return L("sort_filename") end
    if mode==SORT_SIZE then return L("sort_size") end
    if mode==SORT_EXTENSION then return L("sort_extension") end
    if mode == SORT_AUTHOR then return L("sort_author_short") end
    if mode == SORT_SERIES then return L("sort_series_short") end
    if mode == SORT_ADDED then return L("sort_added_short") end
    if mode == SORT_FILEDATE then return L("sort_filedate_short") end
    if mode == SORT_RECENT then return L("sort_recent_short") end
    if mode == SORT_SERIES_INDEX then return L("sort_series_index_short") end
    return L("sort_title_short")
end


function LibraryUI:sortKey(book, mode)
    if mode == SORT_AUTHOR then
        return book.author_sort or first_value(book.authors)
    elseif mode == SORT_SERIES then
        return book.series or "\u{FFFF}"
    elseif mode == SORT_RECENT then
        return tonumber(book.last_read_at) or 0
    elseif mode == SORT_ADDED then
        return tonumber(book.scanned_at or book.added_at) or 0
    elseif mode == SORT_FILEDATE then
        return tonumber(book.filemtime) or 0
    elseif mode == SORT_SERIES_INDEX then
        return tonumber(book.series_index)
    end
    return book.title or ""
end

function LibraryUI:sortBooks(books, mode, reverse)
    local function less(a, b)
        if mode==SORT_FILENAME then
            local aa,bb=Catalog.basename(a.path),Catalog.basename(b.path)
            if aa~=bb then return collate(aa,bb) end
        elseif mode==SORT_SIZE then
            local aa,bb=tonumber(a.filesize) or 0,tonumber(b.filesize) or 0
            if aa~=bb then return aa<bb end
        elseif mode==SORT_EXTENSION then
            local aa,bb=Filters.format(a),Filters.format(b)
            if aa~=bb then return collate(aa,bb) end
        elseif mode == SORT_RECENT or mode == SORT_ADDED or mode == SORT_FILEDATE then
            local field = mode == SORT_RECENT and "last_read_at"
                or mode == SORT_ADDED and "scanned_at"
                or "filemtime"
            local av = tonumber(a[field] or (field=="scanned_at" and a.added_at)) or 0
            local bv = tonumber(b[field] or (field=="scanned_at" and b.added_at)) or 0
            if av ~= bv then return av > bv end
        elseif mode == SORT_SERIES_INDEX then
            local ai = tonumber(a.series_index)
            local bi = tonumber(b.series_index)
            if ai and bi and ai ~= bi then return ai < bi end
            if ai and not bi then return true end
            if bi and not ai then return false end
        elseif mode == SORT_SERIES then
            local as = a.series or "\u{FFFF}"
            local bs = b.series or "\u{FFFF}"
            if as ~= bs then return collate(as, bs) end
            local ai = tonumber(a.series_index)
            local bi = tonumber(b.series_index)
            if ai and bi and ai ~= bi then return ai < bi end
            if ai and not bi then return true end
            if bi and not ai then return false end
        elseif mode == SORT_AUTHOR then
            local aa = a.author_sort or first_value(a.authors)
            local ba = b.author_sort or first_value(b.authors)
            if aa ~= ba then return collate(aa, ba) end
        else
            local at = a.title or ""
            local bt = b.title or ""
            if at ~= bt then return collate(at, bt) end
        end

        local at = a.title or ""
        local bt = b.title or ""
        if at ~= bt then return collate(at, bt) end
        return (a.path or "") < (b.path or "")
    end

    table.sort(books, less)

    if reverse then
        local i, j = 1, #books
        while i < j do
            books[i], books[j] = books[j], books[i]
            i, j = i + 1, j - 1
        end
    end
    return books
end

function LibraryUI:bookSearchText(book)
    return table.concat({
        book.title or "",
        book.authors or "",
        Metadata.seriesText(book),
        book.author_search or "",
        book.date or "",book.publication_year or "",book.publisher or "",book.isbn or "",book.identifier or "",
        book.genres or "",
        book.language or "",
        book.path or "",
    }, "\n")
end

local function sanitizeCardGenres(raw)
    local out={}
    for line in tostring(raw or ""):gmatch("[^\n]+") do
        line=line:gsub("^%s+",""):gsub("%s+$","")
        if line~="" and not line:match("^%d+$") and not line:match("^%d%d%d%d[-.]%d%d[-.]%d%d") and not line:match("^[/\\\\]") and not line:match("^[0-9a-fA-F]{32,}$") then out[#out+1]=line end
    end
    return table.concat(out,", ")
end

function LibraryUI:toBookListItems(books, opts)
    opts = opts or {}
    local items = {}
    local display_meta = {}

    for _, book in ipairs(books) do
        local b = book
        local authors = (b.authors and b.authors ~= "")
            and b.authors:gsub("\n", ", ")
            or L("unknown_author")

        local context = {}
        if opts.series_context and b.series_index and Settings.showSeriesIndex() then
            context[#context + 1] = "#" .. tostring(b.series_index)
        end
        if b.language and b.language ~= "" and Settings.showLanguage() then
            context[#context + 1] = Filters.language(b)
        end
        local genres = Settings.showGenres() and sanitizeCardGenres(b.genres) or ""
        -- Keep card context deterministic and compact. FB2/EPUB keywords are
        -- often free-form and may contain dates or other cataloging noise, so
        -- only sanitized values are rendered in the visible card.
        display_meta[b.path] = {
            title = b.title,
            authors = authors,
            card_context = table.concat(context, ", "),
            genres = genres,
            series = opts.series_context and b.series or Metadata.seriesText(b),
            series_index = nil,
            language = b.language,
        }

        items[#items + 1] = {
            text = b.title or b.path,
            path = b.path,
            file = b.path,
            is_file = true,
            attr = {
                size = b.filesize or 0,
                modification = b.filemtime or 0,
                access = b.last_read_at or 0,
            },
            mandatory = Settings.showFileInfo() and b.filesize
                and util.getFriendlySize(b.filesize) or "",
            libraryx_book = b,
            libraryx_search_text = self:bookSearchText(b),
            callback = function() end,
        }
    end
    return items, display_meta
end

function LibraryUI:showBookDetails(book)
    self:persistNavigation()
    local full=self.repo:getBookDetails(book.id) or book
    if lfs.attributes(full.path,"mode")~="file" then UIManager:show(InfoMessage:new{text=L("missing_book")});return end
    Debug.log("show book details",full.path or "")
    local cover_image
    local bookinfo=(self.plugin.ui and self.plugin.ui.bookinfo) or require("apps/filemanager/filemanagerbookinfo")
    if bookinfo then
        local ok,image=pcall(bookinfo.getCoverImage,bookinfo,nil,full.path)
        if ok then cover_image=image end
        if not full.description or full.description=="" then
            local loaded,props=pcall(bookinfo.getDocProps,bookinfo,full.path)
            if loaded and props then full.description=props.description end
        end
    end
    local viewer
    viewer=BookDetails:new{
        plugin=self.plugin,ui=self,book=full,cover_image=cover_image,
        libraryx_filemanager_menu = self.plugin.ui and self.plugin.ui.menu,
        on_read=function()
            UIManager:close(viewer)
            self:openBook(nil,full)
        end,
        on_favorites=function() self:showFavoriteDialog(full) end,
    }
    self:rememberMenu(viewer)
    Lifecycle.track(viewer)
    UIManager:show(viewer)
end

function LibraryUI:openBook(menu, book)
    if lfs.attributes(book.path,"mode")~="file" then UIManager:show(InfoMessage:new{text=L("missing_book")});return end
    self:persistNavigation()
    Debug.log("open book", book.path)
    local worker=package.loaded.libraryxcoverworker
    if worker then worker.cancel() end
    Lifecycle.markReaderLaunch()
    UIManager:nextTick(function()
        ReaderUI:showReader(book.path)
    end)
end

function LibraryUI:findAuthorByName(name)
    if not name or name == "" then return nil end
    for _, author in ipairs(self.repo:listAuthors()) do
        if author.name == name then return author end
    end
end

function LibraryUI:showBookInfo(book)
    self:showBookDetails(book)
end

function LibraryUI:showGoTo(book)
    local rows = {}
    local authors = util.splitToArray(book.authors or "", "\n")
    for _, name in ipairs(authors) do
        local author = self:findAuthorByName(name)
        if author then
            local a = author
            rows[#rows + 1] = {
                name = a.name,
                mandatory = L("go_to_author"),
                callback = function() self:showGotoAuthor(a) end,
            }
        end
    end

    local seen_series={}
    for _,v in ipairs(Metadata.series(book)) do
        local series=v.path
        if not seen_series[series] then
        seen_series[series]=true
        rows[#rows + 1] = {
            name = series,
            mandatory = L("go_to_series"),
            callback = function()
                self:showGotoSeries(series)
            end,
        }
        end
    end

    rows[#rows + 1] = {
        name = Catalog.dirname(book.path) or "/",
        mandatory = L("folders"),
        callback = function() self:showFolder(Catalog.dirname(book.path) or "/",true) end,
    }

    self:showCatalogList{
        title = L("go_to"),
        rows = rows,
        kind = "goto:" .. tostring(book.id),
        route={kind="goto_book",id=book.id},
        fixed_order = true,
        alphabet_enabled = false,
        show_more = false,
        recreate = function() self:showGoTo(book) end,
    }
end

function LibraryUI:showGotoAuthor(author)
    return self:showBooks(L("authors").." / "..author.name,self:booksForAuthor(author),{
        route={kind="goto_author",id=author.id,name=author.name},sort_context="goto_author",default_sort=SORT_TITLE})
end
function LibraryUI:showGotoSeries(series)
    return self:showSeriesBooks(L("series").." / "..series,self:filtered(self.repo:listBooksBySeries(series),nil,true),nil,nil,{kind="goto_series",name=series})
end

function LibraryUI:removeDeletedBookFromMenu(menu,path)
    if not menu or menu.closed or not menu.full_item_table then return end
    for i=#menu.full_item_table,1,-1 do
        local item=menu.full_item_table[i]
        if item.libraryx_book and item.libraryx_book.path == path then
            table.remove(menu.full_item_table,i)
        end
    end
    if menu.libraryx_source_books then
        for i=#menu.libraryx_source_books,1,-1 do
            if menu.libraryx_source_books[i].path==path then table.remove(menu.libraryx_source_books,i) end
        end
    end
    menu:applySearch(menu.current_query or "")
    self:refreshRoot()
end

function LibraryUI:favoriteName(spec)
    return Settings.get("category_names")[spec.slug] or L(spec.label)
end
function LibraryUI:showFavoriteDialog(book)
    local function rows()
        local result={}
        for _,spec in ipairs(self.repo:listFavoriteCollections()) do
            local slug=spec.slug
            result[#result+1]={text=self:favoriteName(spec),checked=self.repo:hasFavorite(book.id,slug),
                keep_open=true,action=function()
                    self.repo:setFavorite(book.id,slug,not self.repo:hasFavorite(book.id,slug))
                end}
        end
        return result
    end
    Choice.show(L("favorites"),nil,{factory=rows})
end

function LibraryUI:showBookActions(menu,book)
    local pos=menu and menu.last_tap or {}
    require("libraryxpopup").showRows({
        {outline="book",text=Settings.get("tap_read") and L("book_information") or L("read_book"),callback=function()
            if Settings.get("tap_read") then self:showBookDetails(book) else self:openBook(menu,book) end
        end},
        {outline="trash",text=L("delete_book"),disabled=(self.plugin.ui and self.plugin.ui.document and self.plugin.ui.document.file==book.path) or (ReaderUI.instance and ReaderUI.instance.document and ReaderUI.instance.document.file==book.path) or lfs.attributes(book.path,"mode")~="file",callback=function()
            FileManager:showDeleteFileDialog(book.path,function()
                self.repo:deleteBookByPath(book.path)
                self:removeDeletedBookFromMenu(menu,book.path)
            end)
        end},
        {outline="folder",text=L("go_to"),callback=function() self:showGoTo(book) end},
        {outline="scan",text=L("rescan_book"),disabled=lfs.attributes(book.path,"mode")~="file",callback=function()
            self:guardedAction("rescan book",function()
                local ok=require("indexer").new(self.plugin.ui,self.repo):indexFile(book.path,nil,os.time())
                assert(ok,"Book rescan failed")
                self:reloadNavigation()
            end)
        end},
        {outline="favorite",text=L("favorites"),callback=function() self:showFavoriteDialog(book) end},
    },pos.x,pos.y)
end

local upper_cyr = {
    ["а"]="А",["б"]="Б",["в"]="В",["г"]="Г",["д"]="Д",["е"]="Е",["ё"]="Ё",
    ["ж"]="Ж",["з"]="З",["и"]="И",["й"]="Й",["к"]="К",["л"]="Л",["м"]="М",
    ["н"]="Н",["о"]="О",["п"]="П",["р"]="Р",["с"]="С",["т"]="Т",["у"]="У",
    ["ф"]="Ф",["х"]="Х",["ц"]="Ц",["ч"]="Ч",["ш"]="Ш",["щ"]="Щ",["ъ"]="Ъ",
    ["ы"]="Ы",["ь"]="Ь",["э"]="Э",["ю"]="Ю",["я"]="Я",
}

local function firstLetter(text)
    if not text or text == "" then return "#" end
    local c = text:match(util.UTF8_CHAR_PATTERN)
    if not c then return "#" end
    return upper_cyr[c] or c:upper()
end

function LibraryUI:alphabetKey(book, mode)
    if mode == SORT_AUTHOR then
        return book.author_sort or first_value(book.authors)
    elseif mode == SORT_SERIES then
        return book.series or ""
    elseif mode == SORT_TITLE then
        return book.title or ""
    end
end

function LibraryUI:showAlphabet(menu, books, mode)
    local rows,seen={},{}
    -- Work on the actual filtered display order, never the unfiltered snapshot.
    for i,item in ipairs(menu.item_table or {}) do
        local letter=firstLetter(item.libraryx_book and self:alphabetKey(item.libraryx_book,mode) or item.text)
        if not seen[letter] then
            seen[letter]=true
            local position=i
            rows[#rows+1]={text=letter,value=tostring(i),action=function()
                menu:switchItemTable(nil,nil,position)
            end}
        end
    end
    if #rows==0 then return end
    Choice.show(L("alphabet_index"),rows)
end

function LibraryUI:showListScaleDialog(menu,recreate)
    local current=Settings.get("list_density")
    local rows={}
    local function option(value,label)
        rows[#rows+1]={text=label,checked=current==value,radio=true,action=function()
            Settings.set("list_density",value)
            if menu and not menu.closed then menu:updateItems() end
        end}
    end
    option("auto",L("density_auto"))
    for n=3,10 do option(n,string.format(L("books_per_screen"),n)) end
    Choice.show(L("list_scale"),rows)
end

function LibraryUI:showBookListMore(menu,books,mode,recreate)
    menu:showViewOptions()
end

function LibraryUI:showSortDialog(menu, opts)
    local mode=opts.sort_mode
    local reverse=opts.reverse==true
    local rows={}
    local modes=opts.modes or {SORT_TITLE,SORT_AUTHOR,SORT_SERIES,SORT_ADDED,SORT_FILEDATE,SORT_RECENT}
    if not opts.locked_sort then
        for _,value in ipairs(modes) do
            local key=value
            rows[#rows+1]={text=self:sortLabel(key),radio=key==mode,
                callback=function() opts.reload(key,reverse) end}
        end
    end
    rows[#rows+1]={text=L("reverse_order"),toggle=reverse,
        callback=function() opts.reload(mode,not reverse) end}
    Popup.showRows(rows,nil,nil,{centered=true,width_units=330})
end

function LibraryUI:_showBooks(title, books, opts)
    opts = opts or {}

    local locked = opts.locked_sort
    local default_mode,default_reverse=self:contextSort(opts.sort_context,opts.default_sort)
    local mode = locked or opts.sort_mode or default_mode
    local reverse = opts.reverse
    if reverse == nil then reverse = default_reverse end

    self:sortBooks(books, mode, reverse)

    local items, display_meta = self:toBookListItems(opts.logical_blocks and {} or books, {
        series_context = opts.series_context == true,
    })
    local menu
    local function withFolders(book_items)
        if not opts.folder_rows then return book_items end
        local result={}
        for _,row in ipairs(opts.folder_rows) do result[#result+1]=row end
        for _,item in ipairs(book_items) do result[#result+1]=item end
        return result
    end
    items=withFolders(items)
    local function rebuildBlock(block,query)
        local found={}
        query=tostring(query or ""):gsub("^%s+",""):gsub("%s+$","")
        local needle=util.stringLower(query)
        for _,b in ipairs(books) do
            if needle=="" or util.stringLower(self:bookSearchText(b)):find(needle,1,true) then found[#found+1]=b end
        end
        local cap=Settings.get("library_page_limit")
        local total=math.max(1,math.ceil(#found/cap))
        block=math.max(1,math.min(total,math.floor(tonumber(block) or 1)))
        local first=(block-1)*cap+1
        local last=math.min(block*cap,#found)
        local slice={}
        for i=first,last do slice[#slice+1]=found[i] end
        local rows,metadata=self:toBookListItems(slice,{series_context=opts.series_context==true})
        if block>1 then table.insert(rows,1,{text=L("previous_block"),libraryx_outline="up",callback=function() rebuildBlock(block-1,query) end}) end
        if block<total then rows[#rows+1]={text=L("next_block"),libraryx_outline="down",callback=function() rebuildBlock(block+1,query) end} end
        menu.block,menu.block_total,menu.block_count=block,total,#found
        menu.block_first,menu.block_last=#found==0 and 0 or first,last
        menu.current_query=query~="" and query or nil
        menu.full_item_table=rows
        menu.libraryx_display_metadata=metadata
        if menu.nav_route then menu.nav_route.block=block end
        menu:switchItemTable(nil,rows,1)
        self:persistNavigation()
    end
    local function reload(new_mode,new_reverse)
        mode=locked or new_mode
        reverse=new_reverse==true
        if opts.onSortChanged then opts.onSortChanged(mode,reverse)
        elseif opts.sort_context then self:setContextSort(opts.sort_context,mode,reverse)
        elseif not locked then self:setSortMode(mode);self:setSortReverse(reverse) end
        self:sortBooks(books,mode,reverse)
        menu.sort_label=self:sortShortLabel(mode)..(reverse and " ↓" or "")
        if opts.logical_blocks then rebuildBlock(1,menu.current_query);return end
        local fresh,metadata=self:toBookListItems(books,{series_context=opts.series_context==true})
        menu.sort_label=self:sortShortLabel(mode)..(reverse and " ↓" or "")
        menu:replaceItems(withFolders(fresh),metadata)
    end

    menu = AlReaderBookList:new{
        kind=opts.folder_rows and "mixed" or "books",
        title = title,
        item_table = items,
        libraryx_display_metadata = display_meta,
        libraryx_source_books = books,
        onCloseLibrary = function() Lifecycle.closeAll() end,
        onRootTap = function() self:returnToRoot() end,
        libraryx_filemanager_menu = self.plugin.ui and self.plugin.ui.menu,
        sort_label = self:sortShortLabel(mode) .. (reverse and " ↓" or ""),
        libraryx_header_left_icon = opts.header_left_icon,
        libraryx_header_left_icon_size_ratio = opts.header_left_icon_size_ratio,
        libraryx_header_left_callback = opts.header_left_callback,
        onMenuSelect = function(_, item)
            if not item.libraryx_book then if item.callback then item.callback() end;return end
            if Settings.get("tap_read") then self:openBook(menu,item.libraryx_book)
            else self:showBookDetails(item.libraryx_book) end
        end,
        onMenuHold = function(_, item)
            if item.libraryx_book then self:showBookActions(menu, item.libraryx_book)
            elseif item.hold_callback then item.hold_callback()
            elseif item.callback then item.callback() end
        end,
        onSortTap = function()
            self:showSortDialog(menu, {
                modes=opts.modes,
                sort_mode = mode,
                reverse = reverse,
                locked_sort = locked,
                reload = reload,
            })
        end,
        onAlphabetTap = Settings.showAlphabet()
            and function()
                if mode==SORT_TITLE or mode==SORT_AUTHOR or mode==SORT_SERIES then self:showAlphabet(menu, books, mode) end
            end or nil,
        onMoreTap = opts.onMoreTap or function() menu:showViewOptions() end,
        onFiltersTap = function() self:returnToRoot();self:showDataFilters() end,
        onClearFilters = function() self:clearFilters() end,
        onViewSettings = function() self:showListScaleDialog(menu) end,
    }
    self:rememberMenu(menu,opts.route)
    if opts.logical_blocks then
        menu.applySearch=function(_,q) rebuildBlock(1,q) end
        menu.gotoBlock=function(_,b) rebuildBlock(b,menu.current_query) end
        rebuildBlock(1,"")
    end
    Lifecycle.track(menu)
    if opts.onMenuReady then opts.onMenuReady(menu) end
    UIManager:show(menu)
end

function LibraryUI:showBooks(title, books, opts)
    Debug.log("show books begin", title or "", "count=" .. tostring(#(books or {})))
    local ok, err = xpcall(function()
        self:_showBooks(title, books, opts)
    end, debug.traceback)

    if ok then
        Debug.log("show books scheduled", title or "")
        return true
    end

    Debug.log("show books failed", title or "", err)
    UIManager:show(InfoMessage:new{
        text = L("internal_error") .. "\n\n" .. tostring(err),
    })
    return false, err
end


function LibraryUI:showAllBooks(sort_mode, reverse)
    local books = self:catalogBooks(nil,true)
    self:showBooks(L("all_books"), books, {
        route={kind="books"},logical_blocks=true,
        sort_mode = sort_mode or self:getSortMode(),
        reverse = reverse,
        reload = function(new_mode, new_reverse)
            self:showAllBooks(new_mode, new_reverse)
        end,
    })
end

function LibraryUI:guardedAction(label, fn)
    Debug.log("guard begin", label or "")
    local ok, result = xpcall(fn, debug.traceback)
    if ok then
        Debug.log("guard ok", label or "")
        return true, result
    end

    Debug.log("guard failed", label or "", result)
    UIManager:show(InfoMessage:new{
        text = L("internal_error") .. "\n\n" .. tostring(result),
    })
    return false, result
end

function LibraryUI:openSeries(series_name, title)
    return self:guardedAction("open series: " .. tostring(series_name), function()
        Debug.log("series query begin", series_name)
        local books = self:filtered(self.repo:listBooksBySeries(series_name),nil,true)
        Debug.log("series query ok", series_name, "count=" .. tostring(#books))
        self:showSeriesBooks(title, books,nil,nil,{kind="series_books",name=series_name})
    end)
end

function LibraryUI:showSeriesSortDialog(menu,title,books,mode,reverse)
    self:showSortDialog(menu,{
        sort_mode=mode,reverse=reverse,
        modes={SORT_SERIES_INDEX,SORT_TITLE,SORT_AUTHOR,SORT_ADDED,SORT_FILEDATE},
        reload=function(m,r)
            self:setSeriesSortMode(m);self:setSeriesSortReverse(r)
            self:sortBooks(books,m,r)
            local items,meta=self:toBookListItems(books,{series_context=true})
            menu.sort_label=self:sortShortLabel(m)..(r and " ↓" or "")
            menu:replaceItems(items,meta)
        end})
end

function LibraryUI:showSeriesBooks(title, books, sort_mode, reverse,route)
    Debug.log("show series books SAFE CARD",title or "","count="..tostring(#books))
    if reverse==nil then reverse=self:getSeriesSortReverse() end
    local rows,seen={},{}
    local selected=route and (route.series or route.name)
    if selected then
        for _,b in ipairs(books) do
            for _,v in ipairs(Metadata.series(b)) do
                if v.parent==selected and not seen[v.path] then
                    seen[v.path]=true
                    local name,path=v.name,v.path
                    rows[#rows+1]={text=name,libraryx_outline="folder",callback=function()
                        if route.kind=="author_series" then self:showAuthorSeries({id=route.id,name=route.name},path)
                        elseif route.kind=="goto_series" then self:showGotoSeries(path)
                        else self:openSeries(path,L("series").." / "..path) end
                    end}
                end
            end
        end
        table.sort(rows,function(a,b)return collate(a.text,b.text)end)
    end
    return self:showBooks(title,books,{
        folder_rows=#rows>0 and rows or nil,
        sort_mode=sort_mode or self:getSeriesSortMode(),reverse=reverse,
        route=route,series_context = true,modes={SORT_SERIES_INDEX,SORT_TITLE,SORT_AUTHOR,SORT_ADDED,SORT_FILEDATE},
        onSortChanged=function(m,r) self:setSeriesSortMode(m);self:setSeriesSortReverse(r) end,
    })
end

local upper_cyr_catalog = {
    ["а"]="А",["б"]="Б",["в"]="В",["г"]="Г",["д"]="Д",["е"]="Е",["ё"]="Ё",
    ["ж"]="Ж",["з"]="З",["и"]="И",["й"]="Й",["к"]="К",["л"]="Л",["м"]="М",
    ["н"]="Н",["о"]="О",["п"]="П",["р"]="Р",["с"]="С",["т"]="Т",["у"]="У",
    ["ф"]="Ф",["х"]="Х",["ц"]="Ц",["ч"]="Ч",["ш"]="Ш",["щ"]="Щ",["ъ"]="Ъ",
    ["ы"]="Ы",["ь"]="Ь",["э"]="Э",["ю"]="Ю",["я"]="Я",
}

local function catalogFirstLetter(text)
    if not text or text == "" then return "#" end
    local c = text:match(util.UTF8_CHAR_PATTERN)
    if not c then return "#" end
    return upper_cyr_catalog[c] or c:upper()
end

function LibraryUI:getCatalogReverse(kind)
    return G_reader_settings:isTrue(CATALOG_REVERSE_PREFIX .. tostring(kind))
end

function LibraryUI:setCatalogReverse(kind, reverse)
    G_reader_settings:saveSetting(
        CATALOG_REVERSE_PREFIX .. tostring(kind), reverse == true)
end

function LibraryUI:sortCatalogRows(rows, reverse)
    table.sort(rows, function(a, b)
        local an = a.sort_name or a.name or a.text or ""
        local bn = b.sort_name or b.name or b.text or ""
        if an ~= bn then return collate(an, bn) end
        return (tonumber(a.count) or 0) < (tonumber(b.count) or 0)
    end)
    if reverse then
        local i, j = 1, #rows
        while i < j do
            rows[i], rows[j] = rows[j], rows[i]
            i, j = i + 1, j - 1
        end
    end
    return rows
end

function LibraryUI:showCatalogAlphabet(menu, rows)
    local choices,seen={},{}
    for i,item in ipairs(menu.item_table or {}) do
        local letter=catalogFirstLetter(item.libraryx_sort_text or item.text)
        if not seen[letter] then
            seen[letter]=true
            local position=i
            choices[#choices+1]={text=letter,value=tostring(position),action=function()
                menu:switchItemTable(nil,nil,position)
            end}
        end
    end
    if #choices>0 then Choice.show(L("alphabet_index"),choices) end
end

function LibraryUI:showCatalogMore(menu,rows,kind,recreate,alphabet_enabled)
    local reverse=self:getCatalogReverse(kind)
    local choices={
        {text=L("reverse_order"),toggle=reverse,callback=function()
            self:setCatalogReverse(kind,not reverse)
            local items=menu.full_item_table
            local i,j=1,#items
            while i<j do items[i],items[j]=items[j],items[i];i=i+1;j=j-1 end
            menu:replaceItems(items)
        end},
    }
    if alphabet_enabled then
        choices[#choices+1]={text=L("alphabet_index"),outline="library",callback=function()
            self:showCatalogAlphabet(menu, rows)
        end}
    end
    Popup.showRows(choices,nil,nil,{centered=true,width_units=330})
end

function LibraryUI:showCatalogList(opts)
    local rows = {}
    for _, row in ipairs(opts.rows or {}) do
        rows[#rows + 1] = row
    end

    local reverse = opts.fixed_order and false
        or self:getCatalogReverse(opts.kind or "catalog")
    if not opts.fixed_order then
        self:sortCatalogRows(rows, reverse)
    end

    local items = {}
    local menu
    for _, row in ipairs(rows) do
        local r = row
        items[#items + 1] = {
            text = r.name or r.text or "",
            libraryx_search_text = r.search_text or ((r.name or r.text or "").." "..(r.sort_name or "")),
            libraryx_sort_text=r.sort_name,
            mandatory = r.count ~= nil and tostring(r.count) or r.mandatory,
            mandatory_func = r.mandatory_func,
            libraryx_icon = r.icon,
            libraryx_outline=r.outline,
            libraryx_subtitle = r.subtitle,
            callback = r.callback,
            hold_callback = r.hold_callback,
        }
    end

    local function recreate()
        opts.recreate()
    end

    menu = AlReaderCatalogMenu:new{
        title = opts.title,
        onCloseLibrary = function() Lifecycle.closeAll() end,
        onRootTap = function() self:returnToRoot() end,
        item_table = items,
        libraryx_filemanager_menu = self.plugin.ui and self.plugin.ui.menu,
        enable_search = opts.enable_search ~= false,
        show_back = opts.show_back ~= false,
        show_more = opts.show_more ~= false,
        footer_label = opts.footer_label or
            (opts.fixed_order and "" or L("alphabetical_short")),
        onAlphabetTap = Settings.showAlphabet()
            and opts.alphabet_enabled ~= false and not opts.fixed_order
            and function()
                self:showCatalogAlphabet(menu, rows)
            end or nil,
        onFiltersTap=function() self:returnToRoot();self:showDataFilters() end,
        onClearFilters=function() self:clearFilters() end,
        onMoreTap = function()
            menu:showViewOptions({
                {outline="library",text=L("alphabet_index"),callback=function() self:showCatalogAlphabet(menu,rows) end},
            })
        end,
        onStatusTap = function()
            if opts.status_tap then
                opts.status_tap(menu)
            elseif opts.show_more ~= false then
                self:showCatalogMore(
                    menu, rows, opts.kind or "catalog", recreate,
                    opts.alphabet_enabled ~= false)
            end
        end,
    }
    self:rememberMenu(menu,opts.route)
    Lifecycle.track(menu)
    UIManager:show(menu)
    return menu
end

function LibraryUI:letterRows(rows,kind,letter,open)
    local threshold=Settings.get("first_letter_threshold")
    if letter then
        local result={}
        for _,row in ipairs(rows) do if catalogFirstLetter(row.sort_name or row.name)==letter then result[#result+1]=row end end
        return result,false
    end
    if threshold~=-1 and #rows<threshold then return rows,false end
    if #rows==0 then return rows,false end
    local result={}
    for key,bucket in pairs(Catalog.buckets(rows,catalogFirstLetter)) do
        local k=key
        result[#result+1]={name=k,count=bucket.count,outline="folder",callback=function() open(k) end}
    end
    return result,true
end

function LibraryUI:showTitles(reverse,letter)
    local books=self:catalogBooks(nil,true)
    local groups={}
    for _,book in ipairs(books) do
        local name=book.title or book.path
        groups[#groups+1]={name=name,count=1,book=book}
    end
    local rows,grouped=self:letterRows(groups,"titles",letter,function(k) self:showTitles(nil,k) end)
    if grouped then
        return self:showCatalogList{title=L("titles"),rows=rows,kind="titles_letters",route={kind="titles"},
            recreate=function() self:showTitles() end}
    end
    local selected={}
    for _,row in ipairs(rows) do selected[#selected+1]=row.book end
    return self:showBooks(L("titles")..(letter and " / "..letter or ""),selected,{
        route={kind="titles",letter=letter},sort_context="titles",default_sort=SORT_TITLE,reverse=reverse})
end

function LibraryUI:booksForAuthor(author)
    if tonumber(author.id)==0 then
        local out={}
        for _,b in ipairs(self:catalogBooks(nil,true)) do if not b.authors or b.authors=="" then out[#out+1]=b end end
        return out
    end
    return self:filtered(self.repo:listBooksByAuthor(author.id),nil,true)
end
function LibraryUI:showAuthorSeries(author,series)
    local groups=Catalog.authorBooks(self:booksForAuthor(author))
    local label=L("authors").." / "..author.name.." / "..L("expand_series")
    if series then
        return self:showSeriesBooks(label.." / "..series,groups[series] or {},nil,nil,{kind="author_series",id=author.id,name=author.name,series=series})
    end
    local rows={}
    for name,group in pairs(groups) do
        local n=name
        rows[#rows+1]={name=n,count=#group,callback=function() self:showAuthorSeries(author,n) end}
    end
    return self:showCatalogList{title=label,rows=rows,kind="author_series:"..author.id,
        route={kind="author_series",id=author.id,name=author.name},
        recreate=function() self:showAuthorSeries(author) end}
end
function LibraryUI:showAuthor(author)
    local books=self:booksForAuthor(author)
    local groups=Catalog.authorBooks(books)
    local count=Filters.countKeys(groups)
    local rows={}
    if count>0 then rows[1]={text=L("expand_series"),mandatory=tostring(count),libraryx_outline="folder",
        callback=function() self:showAuthorSeries(author) end} end
    return self:showBooks(L("authors").." / "..author.name,books,{
        route={kind="author",id=author.id,name=author.name},sort_context="author_books",default_sort=SORT_TITLE,
        folder_rows=rows})
end
function LibraryUI:showAuthors(letter)
    local rows={}
    local summary=self:scopedSummary()
    local counts=summary.authors
    for _,author in ipairs(self.repo:listAuthors()) do
        local a=author
        if counts[a.name] then rows[#rows+1]={name=a.name,sort_name=a.sort_name,count=counts[a.name],callback=function() self:showAuthor(a) end} end
    end
    local unknown=summary.unknown_authors
    if unknown>0 then rows[#rows+1]={name=L("unknown_author"),count=unknown,callback=function() self:showAuthor{id=0,name=L("unknown_author")} end} end
    rows=self:letterRows(rows,"authors",letter,function(k) self:showAuthors(k) end)
    return self:showCatalogList{title=L("authors")..(letter and " / "..letter or ""),rows=rows,kind="authors",
        route={kind="authors",letter=letter},footer_label=L("authors_short"),recreate=function() self:showAuthors(letter) end}
end
function LibraryUI:showSeries(letter)
    local rows={}
    for name,count in pairs(self:scopedSummary().series) do
        local sr=name
        rows[#rows+1]={name=sr,count=count,callback=function() self:openSeries(sr,L("series").." / "..sr) end}
    end
    rows=self:letterRows(rows,"series",letter,function(k) self:showSeries(k) end)
    return self:showCatalogList{title=L("series")..(letter and " / "..letter or ""),rows=rows,kind="series",
        route={kind="series",letter=letter},footer_label=L("series_short"),recreate=function() self:showSeries(letter) end}
end
function LibraryUI:folderActions(path,view)
    local marks=Settings.get("folder_bookmarks")
    Popup.showRows({
        {outline="folder",text=marks[path] and L("unbookmark_folder") or L("bookmark_folder"),callback=function()
            if marks[path] then marks[path]=nil else marks[path]=true end
            Settings.set("folder_bookmarks",marks)
            if view and not view.closed then self:reloadNavigation() end
        end},
        {outline="scan",text=L("scan_folder"),callback=function() self.plugin:scanLibrary(false,path) end},
    })
end
function LibraryUI:showFolders()
    local rows={}
    local menu
    local root=self.plugin:getLibraryRoot()
    local roots={}
    if root then roots[root]=true end
    for path in pairs(Settings.get("folder_bookmarks")) do roots[path]=true end
    if not root then
        for path in pairs(self:rootSummary().folders) do roots[path]=true end
    end
    for path in pairs(roots) do
        local p=path
        rows[#rows+1]={name=p,outline="folder",callback=function() self:showFolder(p) end,
            hold_callback=function() self:folderActions(p,menu) end}
    end
    menu=self:showCatalogList{title=L("folders"),rows=rows,kind="folders",route={kind="folders"},
        footer_label=L("folders_short"),recreate=function() self:showFolders() end}
    return menu
end
function LibraryUI:showFolder(path,goto_mode)
    if not path or path=="" then return self:showFolders() end
    local dirs,books=Catalog.folderRows(self:catalogBooks(nil,true),path)
    local rows={}
    for name,count in pairs(dirs) do
        local child=path=="/" and "/"..name or path.."/"..name
        rows[#rows+1]={text=name,mandatory=tostring(count),libraryx_outline="folder",
            callback=function() self:showFolder(child,goto_mode) end,
            hold_callback=function() self:folderActions(child) end}
    end
    table.sort(rows,function(a,b) return collate(a.text,b.text) end)
    return self:showBooks(L("folders").." / "..path,books,{
        route={kind=goto_mode and "goto_folder" or "folder",path=path},folder_rows=rows,
        sort_context="folder_books",default_sort=SORT_FILENAME,
        modes={SORT_FILENAME,SORT_TITLE,SORT_AUTHOR,SORT_SERIES,SORT_FILEDATE,SORT_SIZE,SORT_EXTENSION}})
end

local function valuesWithCounts(books, getter)
    local counts = {}
    for _, book in ipairs(books) do
        local values = getter(book)
        if type(values) ~= "table" then values = { values } end
        local seen = {}
        for _, value in ipairs(values) do
            if value and value ~= "" and not seen[value] then
                counts[value] = (counts[value] or 0) + 1
                seen[value] = true
            end
        end
    end
    local out = {}
    for value, count in pairs(counts) do
        out[#out + 1] = { value=value, count=count }
    end
    table.sort(out, function(a, b) return collate(a.value, b.value) end)
    return out
end

function LibraryUI:showFilteredBooks(title, source_books, predicate)
    local books = {}
    for _, book in ipairs(source_books) do
        if predicate(book) then books[#books + 1] = book end
    end
    self:showBooks(title, books, {
        sort_mode = SORT_TITLE,
        reverse = false,
        reload = function(new_mode, new_reverse)
            self:showBooks(title, books, {
                sort_mode = new_mode,
                reverse = new_reverse,
                reload = function() end,
            })
        end,
    })
end

function LibraryUI:showValueFilter(title, books, values, predicate, display)
    local rows = {}
    for _, entry in ipairs(values) do
        local value = entry.value
        local label = display and display(value) or value
        rows[#rows + 1] = {
            name = label,
            count = entry.count,
            callback = function()
                self:showFilteredBooks(
                    title .. " / " .. label,
                    books,
                    function(book) return predicate(book, value) end)
            end,
        }
    end

    self:showCatalogList{
        title = title,
        rows = rows,
        kind = "filter:" .. title,
        footer_label = L("filter_short"),
        recreate = function()
            self:showValueFilter(title, books, values, predicate, display)
        end,
    }
end

function LibraryUI:showLanguageFilter(books)
    local values = valuesWithCounts(books, function(book)
        return book.language
    end)
    self:showValueFilter(L("filter_language"), books, values,
        function(book, value) return book.language == value end,
        function(value) return value:upper() end)
end

function LibraryUI:showGenreFilter(books)
    local values = valuesWithCounts(books, function(book)
        local out = {}
        for value in (book.genres or ""):gmatch("[^\n]+") do
            out[#out + 1] = value
        end
        return out
    end)
    self:showValueFilter(L("filter_genres"), books, values,
        function(book, value)
            for genre in (book.genres or ""):gmatch("[^\n]+") do
                if genre == value then return true end
            end
            return false
        end)
end

function LibraryUI:showFormatFilter(books)
    local values = valuesWithCounts(books, function(book)
        local path = (book.path or ""):lower()
        if path:match("%.fb2%.zip$") then return "FB2.ZIP" end
        return book.format or ""
    end)
    self:showValueFilter(L("filter_format"), books, values,
        function(book, value)
            local path = (book.path or ""):lower()
            local fmt = path:match("%.fb2%.zip$") and "FB2.ZIP" or (book.format or "")
            return fmt == value
        end)
end

function LibraryUI:showScanDateFilter(books)
    local values = valuesWithCounts(books, function(book)
        local ts = tonumber(book.added_at)
        return ts and os.date("%Y-%m-%d", ts) or nil
    end)
    table.sort(values, function(a, b) return a.value > b.value end)
    self:showValueFilter(L("filter_scan_date"), books, values,
        function(book, value)
            local ts = tonumber(book.added_at)
            return ts and os.date("%Y-%m-%d", ts) == value
        end)
end

function LibraryUI:showFileNoveltyFilter(books)
    local now = os.time()
    local day = 24 * 60 * 60
    local buckets = {
        { text=L("today"), count=0, min=0, max=day },
        { text=L("last_7_days"), count=0, min=day, max=7*day },
        { text=L("last_30_days"), count=0, min=7*day, max=30*day },
        { text=L("older"), count=0, min=30*day, max=math.huge },
    }
    for _, book in ipairs(books) do
        local age = math.max(0, now - (tonumber(book.filemtime) or 0))
        for _, bucket in ipairs(buckets) do
            if age >= bucket.min and age < bucket.max then
                bucket.count = bucket.count + 1
                break
            end
        end
    end

    local rows = {}
    for _, bucket in ipairs(buckets) do
        local b = bucket
        rows[#rows + 1] = {
            text = b.text,
            mandatory = tostring(b.count),
            callback = function()
                self:showFilteredBooks(
                    L("filter_file_novelty") .. " / " .. b.text,
                    books,
                    function(book)
                        local age = math.max(0, now - (tonumber(book.filemtime) or 0))
                        return age >= b.min and age < b.max
                    end)
            end,
        }
    end
    self:showCatalogList{
        title = L("filter_file_novelty"),
        rows = rows,
        kind = "filter:file_novelty",
        footer_label = L("filter_short"),
        fixed_order = true,
        alphabet_enabled = false,
        recreate = function() self:showFileNoveltyFilter(books) end,
    }
end

function LibraryUI:showAdditionalFilter(books)
    local specs = {
        {
            text=L("with_series"),
            predicate=function(book) return book.series and book.series ~= "" end,
        },
        {
            text=L("without_series"),
            predicate=function(book) return not book.series or book.series == "" end,
        },
        {
            text=L("started_books"),
            predicate=function(book)
                return (tonumber(book.percent_finished) or 0) > 0
                    and (tonumber(book.percent_finished) or 0) < 1
            end,
        },
        {
            text=L("unopened_books"),
            predicate=function(book) return not book.last_read_at end,
        },
    }
    local rows = {}
    for _, spec in ipairs(specs) do
        local count = 0
        for _, book in ipairs(books) do
            if spec.predicate(book) then count = count + 1 end
        end
        local sp = spec
        rows[#rows + 1] = {
            text = sp.text,
            mandatory = tostring(count),
            callback = function()
                self:showFilteredBooks(
                    L("filter_additional") .. " / " .. sp.text,
                    books, sp.predicate)
            end,
        }
    end
    self:showCatalogList{
        title = L("filter_additional"),
        rows = rows,
        kind = "filter:additional",
        footer_label = L("filter_short"),
        fixed_order = true,
        alphabet_enabled = false,
        recreate = function() self:showAdditionalFilter(books) end,
    }
end

local filter_fields={
    {key="language",label="filter_language"},
    {key="genres",label="filter_genres"},
    {key="scan_date",label="filter_scan_date"},
    {key="novelty",label="filter_file_novelty"},
    {key="format",label="filter_format"},
    {key="text",label="filter_additional"},
    {key="status",label="filter_reading_state"},
}
function LibraryUI:showFilterValues(field,label)
    local function display(value)
        return (field=="novelty" or field=="status" or field=="genres" and value:match("^group:")) and L(value) or value
    end
    local function rows()
        local result={}
        local counts=Filters.counts(self:catalogBooks(field),field)
        local state=self.filters
        if field=="genres" then
            for value in pairs(state.genres or {}) do counts[value]=counts[value] or 0 end
        elseif state[field] then counts[state[field]]=counts[state[field]] or 0 end
        result[1]={text=L("filter_any"),checked=not state[field],radio=field~="genres",keep_open=true,
            action=function() self.filters[field]=nil;self:saveFilters() end}
        local keys,seen={},{}
        local ordered=field=="novelty" and Filters.age_order or field=="genres" and Filters.genre_order or {}
        for _,value in ipairs(ordered) do
            keys[#keys+1]=value;seen[value]=true;counts[value]=counts[value] or 0
        end
        local more={}
        for value in pairs(counts) do if not seen[value] then more[#more+1]=value end end
        table.sort(more,function(a,b) return collate(display(a),display(b)) end)
        for _,value in ipairs(more) do keys[#keys+1]=value end
        for _,value in ipairs(keys) do
            local key=value
            if field=="genres" then
                local v=(state.genres or {})[key] or 0
                local mark=v==1 and "+" or v==-1 and "−" or "○"
                result[#result+1]={text=display(key),value=mark.."  "..counts[key],keep_open=true,
                    action=function()
                        local genres=self.filters.genres or {}
                        local old=genres[key]
                        if old==1 then genres[key]=-1
                        elseif old==-1 then genres[key]=nil
                        else genres[key]=1 end
                        self.filters.genres=next(genres) and genres or nil
                        self:saveFilters()
                    end}
            else
                result[#result+1]={text=display(key).."  ("..counts[key]..")",checked=state[field]==key,radio=true,
                    keep_open=true,action=function()
                        self.filters[field]=key;self:saveFilters()
                    end}
            end
        end
        return result
    end
    local view=Choice.show(label,nil,{factory=rows})
    self:rememberMenu(view,{kind="filter_values",field=field,label=label})
    return view
end
function LibraryUI:showFilterText()
    local dialog
    local function apply(value)
        UIManager:close(dialog)
        value=tostring(value or ""):gsub("^%s+",""):gsub("%s+$","")
        self.filters.text=value~="" and value or nil
        self:saveFilters()
    end
    dialog=InputDialog:new{title=L("filter_additional"),input=self.filters.text or "",buttons={{
        {text=L("cancel"),callback=function() UIManager:close(dialog) end},
        {text=L("done"),is_enter_default=true,callback=function() apply(dialog:getInputText()) end},
    },{{text=L("clear_search"),callback=function() apply("") end}}}}
    Lifecycle.track(dialog);UIManager:show(dialog);dialog:onShowKeyboard()
end
function LibraryUI:showDataFilters()
    local rows={}
    for _,spec in ipairs(filter_fields) do
        local field,label=spec.key,spec.label
        rows[#rows+1]={name=L(label),outline="filter",mandatory_func=function()
            local v=self.filters[field]
            if field=="genres" and v then
                local names={}
                for k,mark in pairs(v) do names[#names+1]=(mark==1 and "+" or "−")..(k:match("^group:") and L(k) or k) end
                table.sort(names)
                return table.concat(names,", ")
            end
            if v and (field=="novelty" or field=="status") then v=L(v) end
            return v or L("filter_any")
        end,callback=function()
            if field=="text" then self:showFilterText()
            else self:showFilterValues(field,L(label)) end
        end}
    end
    rows[#rows+1]={name=L("clear_filters"),outline="filter",callback=function()
        self.filters={};self:saveFilters()
    end}
    rows[#rows+1]={name=L("all_books"),mandatory_func=function() return tostring(self:rootCounts().books) end,
        callback=function() self:showAllBooks() end}
    self.filter_view=self:showCatalogList{title=L("data_filters"),rows=rows,kind="filterlist",fixed_order=true,
        route={kind="filters"},alphabet_enabled=false,recreate=function() self:showDataFilters() end}
    return self.filter_view
end

function LibraryUI:favoriteLabel(slug)
    if not slug then return L("favorite_all") end
    for _, spec in ipairs(self.repo:listFavoriteCollections()) do
        if spec.slug == slug then return self:favoriteName(spec) end
    end
    return L("favorite_all")
end

function LibraryUI:showFavoritePicker(menu,current_slug)
    local choices={{slug=false,label="favorite_all"}}
    for _,spec in ipairs(self.repo:listFavoriteCollections()) do choices[#choices+1]=spec end
    local rows={}
    for _,choice in ipairs(choices) do
        local slug=choice.slug or nil
        rows[#rows+1]={text=slug and self:favoriteName(choice) or L(choice.label),checked=slug==current_slug,radio=true,action=function()
            if menu then UIManager:close(menu) end
            self:showFavorites(slug)
        end}
    end
    Choice.show(L("favorites"),rows)
end

function LibraryUI:showFavorites(slug)
    local selected_slug=slug
    local books=self:filtered(self.repo:listFavoriteBooks(selected_slug),nil,true)
    local title=L("favorites") .. " / " .. self:favoriteLabel(selected_slug)
    local menu
    local function picker()
        if menu then self:showFavoritePicker(menu,selected_slug) end
    end
    local function options(mode,reverse)
        return {
            sort_mode=mode,reverse=reverse,
            route={kind="favorites",slug=selected_slug},sort_context="favorites",
            header_left_icon="appbar.menu",
            header_left_icon_size_ratio=0.78,
            header_left_callback=picker,
            onMenuReady=function(m) menu=m end,
        }
    end
    local mode,reverse=self:contextSort("favorites",SORT_TITLE)
    local opts=options(mode,reverse)
    opts.reload=function(new_mode,new_reverse)
        self:setSortMode(new_mode)
        self:setSortReverse(new_reverse)
        local next_opts=options(new_mode,new_reverse)
        next_opts.reload=function() end
        self:showBooks(title,books,next_opts)
    end
    self:showBooks(title,books,opts)
end

function LibraryUI:showLast100()
    local books=self:catalogBooks(nil,true)
    local recent={}
    for _,b in ipairs(books) do if b.last_read_at then recent[#recent+1]=b end end
    self:sortBooks(recent,SORT_RECENT,false)
    while #recent>100 do table.remove(recent) end
    return self:showBooks(L("last100"),recent,{route={kind="recent"},locked_sort=SORT_RECENT,reverse=false})
end
function LibraryUI:openRandomBook(path)
    local books=self:catalogBooks(nil,true)
    if #books==0 then return end
    local chosen
    if path then for _,book in ipairs(books) do if book.path==path then chosen=book;break end end end
    chosen=chosen or books[math.random(#books)]
    local menu
    return self:showBooks(L("random_book"),{chosen},{
        route={kind="random",path=chosen.path},locked_sort=SORT_TITLE,
        onMenuReady=function(m) menu=m;m.footer_more_icon="random" end,
        onMoreTap=function()
            local all=self:catalogBooks(nil,true)
            if #all==0 then return end
            local next_book=all[math.random(#all)]
            if #all>1 and next_book.path==chosen.path then
                for _,b in ipairs(all) do if b.path~=chosen.path then next_book=b;break end end
            end
            chosen=next_book
            local fresh,meta=self:toBookListItems({chosen},{})
            menu.nav_route.path=chosen.path;menu.libraryx_source_books={chosen}
            menu:replaceItems(fresh,meta)
        end})
end

function LibraryUI:returnToRoot()
    local root=self.plugin.library_menu
    for i=#self.menus,1,-1 do
        local view=self.menus[i]
        if view~=root then
            if UIManager:isWidgetShown(view) then UIManager:close(view) end
            table.remove(self.menus,i)
        end
    end
    if not root or not UIManager:isWidgetShown(root) then self:showRoot() else self:refreshRoot() end
    self:persistNavigation()
end

function LibraryUI:rootItems()
    local rows = {
        {icon=Icons.FOLDER,outline="folder",name=L("all_books"),
            mandatory_func=function() return tostring(self:rootCounts().books) end,callback=function() self:showAllBooks() end},
        {icon=Icons.USERS,outline="folder",name=L("authors"),mandatory_func=function() return tostring(self:rootCounts().authors) end,
            callback=function() self:showAuthors() end},
        {icon=Icons.SERIES,outline="folder",name=L("series"),mandatory_func=function() return tostring(self:rootCounts().series) end,
            callback=function() self:showSeries() end},
        {icon=Icons.TITLES,outline="folder",name=L("titles"),mandatory_func=function() return tostring(self:rootCounts().titles) end,
            callback=function() self:showTitles() end},
        {icon=Icons.FOLDER,outline="folder",name=L("folders"),subtitle=L("folders_hint"),
            callback=function() self:showFolders() end},
        {icon=Icons.RANDOM,outline="random",name=L("random_book"),subtitle=L("random_hint"),
            callback=function() self:openRandomBook() end},
        {icon=Icons.FILTER,outline="filter",name=L("data_filters"),subtitle=L("filters_hint"),
            callback=function() self:showDataFilters() end},
        {icon=Icons.REFRESH,outline="scan",name=L("scan_library"),subtitle=L("scan_hint"),
            mandatory_func=function()
                local n=self.repo:pendingMetadataCount(require("indexer").METADATA_VERSION)
                return n>0 and (L("metadata_pending")..": "..n) or ""
            end,
            callback=function() self.plugin:scanLibrary(false) end},
    }

    if not Settings.get("filter_list") then
        table.remove(rows,7)
        for i,spec in ipairs(filter_fields) do
            local field,label=spec.key,spec.label
            table.insert(rows,6+i,{outline="filter",name=L(label),
                mandatory_func=function()
                    local v=self.filters[field]
                    if type(v)=="table" then return tostring(Filters.countKeys(v)) end
                    return v or L("filter_any")
                end,callback=function() if field=="text" then self:showFilterText() else self:showFilterValues(field,L(label)) end end})
        end
    end
    local items = {}
    for _, row in ipairs(rows) do
        items[#items + 1] = {
            text = row.name,
            libraryx_icon = row.icon,
            libraryx_outline = row.outline,
            libraryx_subtitle = row.subtitle,
            mandatory_func = row.mandatory_func,
            callback = row.callback,
        }
    end

    return items
end

function LibraryUI:showRoot()
    Debug.log("open library root")
    local function books() return self:catalogBooks() end
    local menu
    local items=self:rootItems()
    menu = AlReaderCatalogMenu:new{
        title = L("library"),
        item_table = items,
        libraryx_filemanager_menu = self.plugin.ui and self.plugin.ui.menu,
        root_view = true,
        current_query=self.root_query,
        filter_list_config=Settings.get("filter_list"),
        total_count = function() return self:rootCounts().books end,
        onSearchTap = function()
            menu:showSearchDialog()
        end,
        onCloseLibrary = function() Lifecycle.closeAll() end,
        onRootTap = function() self:returnToRoot() end,
        onFiltersTap=function() self:showDataFilters() end,
        onClearFilters=function() self:clearFilters() end,
        onMoreTap=function()
            menu:showViewOptions({
                {outline="book",text=L("open_last_book"),callback=function() self.plugin:openLastBook(menu) end},
                {outline="scan",text=L("recently_added"),callback=function() self:showScanDateFilter(books()) end},
                {outline="book",text=L("last100"),callback=function() self:showLast100() end},
                {outline="favorite",text=L("favorites"),callback=function() self:showFavorites() end},
                {outline="settings",text=L("settings"),callback=function() SettingsUI.show(self.plugin.ui and self.plugin.ui.menu,self.plugin) end},
                {outline="trash",text=L("clear_index"),callback=function()
                    UIManager:show(ConfirmBox:new{text=L("clear_index_confirm"),ok_callback=function()
                        self.repo:clearIndex();self:returnToRoot();self:refreshRoot()
                    end})
                end},
            })
        end,
        enable_search = true,
        -- When LibraryX is opened from ReaderUI, the current book remains
        -- underneath. A back affordance closes only the library root and
        -- returns directly to the same reading session.
        show_back = self.plugin.ui and self.plugin.ui.document ~= nil,
        show_more = false,
        footer_label = "",
    }
    menu.applySearch=function(_,q) self:setRootSearch(q) end
    self.plugin.library_ui = self
    self.plugin.library_menu = menu
    self:rememberMenu(menu,{kind="root"})
    Lifecycle.track(menu)
    UIManager:show(menu)
end

return LibraryUI
