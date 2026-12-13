local InfoMessage = require("ui/widget/infomessage")
local PathChooser = require("ui/widget/pathchooser")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local LibraryRepo = require("libraryrepo")
local function lazy(name)
    return setmetatable({}, {__index=function(_,key) return require(name)[key] end})
end
local LibraryUI=lazy("libraryui")
local Scanner=lazy("scanner")
local Debug = require("libraryxdebug")
local DebugUI = require("debugui")
local L = require("libraryxi18n").t
local SettingsUI = require("libraryxsettingsui")
local Settings = require("libraryxsettings")
local Updater=lazy("libraryxupdater")
local Icons = require("libraryxmenuicons")
local Lifecycle = require("libraryxlifecycle")

local ROOT_KEY = "libraryx_library_root"
local START_WITH_VALUE = "libraryx"
local initial_takeover_done = false
local expect_initial_takeover = false

local LibraryX = WidgetContainer:extend{
    name = "libraryx",
    is_doc_only = false,
}

LibraryX.MENU_ORDER = {
    "libraryx_open",
    "libraryx_last_book",
    "libraryx_favorites",
    "libraryx_folder",
    "libraryx_scan",
    "libraryx_settings",
    "libraryx_updates",
    "libraryx_about",
    "libraryx_debug",
}

function LibraryX:_extendMenuOrder()
    local ok, order = pcall(require, "ui/elements/filemanager_menu_order")
    if not ok or type(order) ~= "table"
            or type(order["KOMenu:menu_buttons"]) ~= "table" then
        return
    end
    local buttons = order["KOMenu:menu_buttons"]
    for _, id in ipairs(buttons) do
        if id == "libraryx_tab" then
            order.libraryx_tab = LibraryX.MENU_ORDER
            return
        end
    end

    local insert_at = 2
    for i, id in ipairs(buttons) do
        if id == "bookshelf_tab" then
            insert_at = i + 1
            break
        end
    end
    table.insert(buttons, insert_at, "libraryx_tab")
    order.libraryx_tab = LibraryX.MENU_ORDER
end

function LibraryX:_extendReaderMenuOrder()
    local ok, order = pcall(require, "ui/elements/reader_menu_order")
    if not ok or type(order) ~= "table"
            or type(order["KOMenu:menu_buttons"]) ~= "table" then
        return
    end

    local buttons = order["KOMenu:menu_buttons"]
    for _, id in ipairs(buttons) do
        if id == "libraryx_reader" then
            order.libraryx_reader = LibraryX.MENU_ORDER
            return
        end
    end

    local insert_at = #buttons + 1
    for i, id in ipairs(buttons) do
        if id == "filemanager" then
            insert_at = i + 1
            break
        end
    end
    table.insert(buttons, insert_at, "libraryx_reader")
    -- ReaderMenu top-level entries are submenus in MenuSorter. Point the
    -- Reader tab at the exact same LibraryX menu order as FileManager so both
    -- contexts stay in lockstep.
    order.libraryx_reader = LibraryX.MENU_ORDER
end

function LibraryX:registerStartWith()
    local ok, FMMenu = pcall(require, "apps/filemanager/filemanagermenu")
    if not ok or not FMMenu or type(FMMenu.getStartWithMenuTable) ~= "function" then
        Debug.log("start_with registration unavailable")
        return
    end
    if FMMenu._libraryx_start_with_patched then return end
    FMMenu._libraryx_start_with_patched = true
    local orig = FMMenu.getStartWithMenuTable
    FMMenu.getStartWithMenuTable = function(fm_menu)
        local result = orig(fm_menu)
        if type(result) ~= "table" or type(result.sub_item_table) ~= "table" then
            return result
        end
        local found = false
        for _, entry in ipairs(result.sub_item_table) do
            if entry.text == L("libraryx") then found = true; break end
        end
        if not found then
            table.insert(result.sub_item_table, {
                text = L("libraryx"),
                radio = true,
                checked_func = function()
                    return G_reader_settings:readSetting("start_with") == START_WITH_VALUE
                end,
                callback = function(touchmenu_instance)
                    G_reader_settings:saveSetting("start_with", START_WITH_VALUE)
                    G_reader_settings:flush()
                    initial_takeover_done = true
                    expect_initial_takeover = false
                    if touchmenu_instance and touchmenu_instance.closeMenu then
                        touchmenu_instance:closeMenu()
                    end
                    if self.ui and not self.ui.document then
                        self:openLibrary()
                    end
                end,
            })
        end
        local orig_text = result.text_func
        result.text_func = function()
            if G_reader_settings:readSetting("start_with") == START_WITH_VALUE then
                return L("start_with_libraryx")
            end
            return orig_text and orig_text() or ""
        end
        return result
    end
end

function LibraryX:init()
    Debug.log("plugin init")
    SettingsUI.bind(self)

    if not (self.ui and self.ui.menu) then return end

    if self.ui.document then
        self:_extendReaderMenuOrder()
        self.ui.menu:registerToMainMenu(self)
        -- ReaderMenu builds and caches tab_item_table before external plugins
        -- are instantiated. Invalidate that cache so the next menu open runs
        -- setUpdateItemTable() again with LibraryX in registered_widgets and
        -- with the updated reader_menu_order.
        self.ui.menu.tab_item_table = nil
        return
    end

    self:_extendMenuOrder()
    self:registerStartWith()
    self.ui.menu:registerToMainMenu(self)
    UIManager:scheduleIn(2, function()
        if self.ui and not self.ui.document then
            Updater.checkBackground()
        end
    end)
    if G_reader_settings:readSetting("start_with") == START_WITH_VALUE
            and not initial_takeover_done then
        initial_takeover_done = true
        expect_initial_takeover = true
        UIManager:nextTick(function()
            if expect_initial_takeover and self.ui and not self.ui.document then
                expect_initial_takeover = false
                self:openLibrary()
            end
        end)
    end
end

function LibraryX:onShow()
    if self.ui and self.ui.document then return end
    if expect_initial_takeover then
        expect_initial_takeover = false
        self:openLibrary()
    end
end

function LibraryX:onResume()
    if self.ui and not self.ui.document then
        Updater.checkBackground()
    end
end

function LibraryX:onNetworkConnected()
    if self.ui and not self.ui.document then
        Updater.checkBackground()
    end
end

-- KOReader's Exit/Restart event reaches plugins before the host UI starts its
-- CloseWidget cascade. Latch that intent so a Reader close caused by a real
-- application exit is distinguishable from the ordinary "close book -> return
-- to LibraryX" path.
function LibraryX:onExit()
    local worker=package.loaded.libraryxcoverworker
    if worker then worker.cancel() end
    Lifecycle.noteExit()
end
LibraryX.onRestart = LibraryX.onExit

function LibraryX:onCloseDocument()
    if self.ui and self.ui.document and self.ui.doc_settings then
        local file=self.ui.document.file
        local percent=self.ui.doc_settings:readSetting("percent_finished")
        local engine=self.ui.rolling or self.ui.paging
        if engine and engine.getLastPercent then
            local ok,value=pcall(engine.getLastPercent,engine)
            if ok and type(value)=="number" then percent=value end
        end
        local status=require("ui/widget/booklist").getBookStatus(file)
        local repo=LibraryRepo.new()
        local when=os.time()
        local ok,err=pcall(repo.updateReadingState,repo,file,when,percent,status)
        if ok then Lifecycle.refreshReadingState(file,when,percent,status) end
        repo.storage:close()
        if not ok then Debug.log("reading state update failed",err) end
    end
    -- CloseDocument is the last point where ReaderUI still owns the document.
    -- On a Reader -> Reader switch, keep the original LibraryX provenance for
    -- the replacement reader. On Exit/Restart, never arm a return.
    if Lifecycle.isExiting() then
        Lifecycle.clearReaderReturn()
        return
    end
    if self.ui and self.ui.tearing_down then
        return
    end
    Lifecycle.prepareReaderReturn()
end

function LibraryX:onCloseWidget()
    -- FileManager sets tearing_down when it is being replaced by ReaderUI.
    -- LibraryX deliberately stays parked underneath so closing the book can
    -- return to the same library view.
    if self.ui and self.ui.tearing_down and not Lifecycle.isExiting() then
        return
    end

    -- ReaderUI has already set self.document=nil by the time CloseWidget is
    -- dispatched, so the return decision must be armed earlier by
    -- onCloseDocument().
    if not Lifecycle.isExiting() and Lifecycle.consumeClosePreservation() then
        return
    end

    Lifecycle.closeAll()
    self.library_menu = nil
    self.library_ui = nil
end

function LibraryX:getLibraryRoot()
    return G_reader_settings:readSetting(ROOT_KEY)
end

function LibraryX:refreshLibraryMenu()
    if self.library_ui and self.library_menu and not self.library_menu.closed and UIManager:isWidgetShown(self.library_menu) then
        self.library_ui:reloadNavigation()
    elseif self.library_menu and not self.library_menu.closed then self.library_menu:updateItems() end
end

function LibraryX:setLibraryRoot(path)
    G_reader_settings:saveSetting(ROOT_KEY, path)
    Debug.log("library root set", path)
    self:refreshLibraryMenu()
end

function LibraryX:chooseLibraryRoot()
    local chooser = PathChooser:new{
        title = L("choose_libraryx_folder"),
        path = self:getLibraryRoot()
            or G_reader_settings:readSetting("home_dir")
            or "/mnt/us",
        select_directory = true,
        select_file = false,
        show_files = false,
        onConfirm = function(path)
            self:setLibraryRoot(path)
            UIManager:show(InfoMessage:new{
                text = L("folder_selected") .. "\n" .. path,
                timeout = 3,
            })
        end,
    }
    UIManager:show(chooser)
end

function LibraryX:_scanLibraryWrapped(root, force_reindex)
    local worker=package.loaded.libraryxcoverworker
    if worker then worker.cancel() end
    local Trapper = require("ui/trapper")
    Trapper:setPausedText(L("scan_paused"), L("abort"), L("continue"))

    Debug.log("scan start", root)
    if not Trapper:info(L("scanning") .. "\n\n" .. root) then
        Debug.log("scan cancelled before traversal")
        return
    end

    local repo = LibraryRepo.new()
    local scanner = Scanner.new(self.ui, repo)
    local profile=require("libraryxscanprofile").new(scanner)
    if profile then profile:attach() end
    local cancelled = false
    local last_ui_update = 0
    local clock=require("ui/time")
    local last_refresh=clock.now()
    local latest_stats

    local ok, stats = pcall(scanner.scanRoot, scanner, root, {
        force_reindex = force_reindex == true,
        simple_types=Settings.get("scan_simple"),
        include_hidden=Settings.get("scan_hidden"),
        respect_nomedia=Settings.get("scan_nomedia"),
        exclude_extensions=Settings.get("scan_exclude"),
        should_cancel = function()
            return cancelled
        end,
        on_metadata_fallback=function(path,err) Debug.log("metadata fallback",path,err) end,
        on_error = function(path, err)
            Debug.log("scan error", path, err)
        end,
        on_progress = function(st, path, flush)
            latest_stats=st
            local processed = st.indexed + st.unchanged + st.errors
            if processed-last_ui_update>=10 and clock.now()-last_refresh>=clock.s(0.75) then
                if flush then flush() end
                last_refresh=clock.now()
                last_ui_update = processed
                local text = string.format(
                    "%s\n\n%s: %d\n%s: %d\n%s: %d\n%s: %d\n\n%s",
                    L("scan_progress"),
                    L("files_seen"), st.visited,
                    L("indexed"), st.indexed,
                    L("unchanged"), st.unchanged,
                    L("errors"), st.errors,
                    path)
                local t=clock.now()
                local keep=Trapper:info(text)
                if profile then profile:add("ui_progress",clock.to_number(clock.now()-t)) end
                if not keep then
                    cancelled = true
                    Debug.log("scan cancel requested", "visited=" .. st.visited)
                end
            end
            if profile then profile:report(st,false) end
        end,
    })

    if profile then profile:close(ok and stats or latest_stats) end
    repo.storage:close()
    Trapper:clear()

    if not ok then
        Debug.log("scan fatal", stats)
        UIManager:show(InfoMessage:new{
            text = L("scan_failed") .. "\n\n" .. tostring(stats),
        })
        return
    end

    if stats.cancelled or cancelled then
        Debug.log("scan cancelled",
            "visited=" .. stats.visited,
            "indexed=" .. stats.indexed,
            "unchanged=" .. stats.unchanged)
        UIManager:show(InfoMessage:new{
            text = string.format(
                "%s\n\n%s: %d\n%s: %d\n%s: %d\n%s: %d",
                L("scan_cancelled"),
                L("files_seen"), stats.visited,
                L("indexed"), stats.indexed,
                L("unchanged"), stats.unchanged,
                L("errors"), stats.errors),
        })
        self:refreshLibraryMenu()
        return
    end

    Debug.log("scan finish",
        "visited=" .. stats.visited,
        "indexed=" .. stats.indexed,
        "unchanged=" .. stats.unchanged,
        "unsupported=" .. stats.unsupported,
        "errors=" .. stats.errors)

    self:refreshLibraryMenu()
    UIManager:show(InfoMessage:new{
        text = string.format(
            "%s\n\n%s: %d\n%s: %d\n%s: %d\n%s: %d\n%s: %d",
            L("scan_complete"),
            L("files_seen"), stats.visited,
            L("indexed"), stats.indexed,
            L("unchanged"), stats.unchanged,
            L("unsupported"), stats.unsupported,
            L("errors"), stats.errors) .. "\n"..L("metadata_fallback")..": "..tostring(stats.metadata_fallback or 0),
    })
end

function LibraryX:scanLibrary(force_reindex,selected_root)
    local root = selected_root or self:getLibraryRoot()
    if not root then
        UIManager:show(InfoMessage:new{
            text = L("choose_folder_first"),
            timeout = 3,
        })
        self:chooseLibraryRoot()
        return
    end

    local Trapper = require("ui/trapper")
    Trapper:wrap(function()
        local ok, err = xpcall(function()
            self:_scanLibraryWrapped(root, force_reindex)
        end, debug.traceback)
        if not ok then
            Debug.log("scan uncaught error", err)
            Trapper:clear()
            UIManager:show(InfoMessage:new{
                text = L("internal_error") .. "\n\n" .. tostring(err),
            })
        end
    end)
end

function LibraryX:openLibrary()
    SettingsUI.bind(self)
    local ui = LibraryUI.new(self)
    ui:restoreNavigation()
    if Settings.scanOnOpen() then
        UIManager:scheduleIn(0.2, function()
            if self.ui and not self.ui.document then
                self:scanLibrary(false)
            end
        end)
    end
end

function LibraryX:getLastBookPath()
    local path = G_reader_settings:readSetting("lastfile")
    if type(path) ~= "string" or path == "" then return nil end
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(path, "mode") ~= "file" then return nil end
    return path
end

function LibraryX:openLastBook(from_menu)
    local path = self:getLastBookPath()
    if not path then
        UIManager:show(InfoMessage:new{
            text = L("last_book_unavailable"),
            timeout = 3,
        })
        return false
    end

    -- When LibraryX is already over the same ReaderUI document, this action is
    -- simply a fast "return to book" command; don't re-open the document.
    if self.ui and self.ui.document and self.ui.document.file == path then
        if from_menu then
            UIManager:close(from_menu)
            if self.library_menu == from_menu then self.library_menu = nil end
        end
        return true
    end

    local worker=package.loaded.libraryxcoverworker
    if worker then worker.cancel() end
    Lifecycle.markReaderLaunch()
    UIManager:nextTick(function()
        require("apps/reader/readerui"):showReader(path)
    end)
    return true
end

function LibraryX:_openLibraryFromHostMenu()
    if self.ui and self.ui.document and self.ui.menu
            and self.ui.menu.onTapCloseMenu then
        self.ui.menu:onTapCloseMenu()
        UIManager:nextTick(function()
            if self.ui and self.ui.document then self:openLibrary() end
        end)
        return
    end
    self:openLibrary()
end

function LibraryX:showDebugMenu()
    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    dialog = ButtonDialog:new{
        title = L("debug_title"),
        buttons = {
            {
                {
                    text = L("report"),
                    callback = function()
                        UIManager:close(dialog)
                        DebugUI.report(self)
                    end,
                },
                {
                    text = L("clear_log"),
                    callback = function()
                        Debug.clear()
                        UIManager:close(dialog)
                        UIManager:show(InfoMessage:new{
                            text = L("log_cleared"),
                            timeout = 2,
                        })
                    end,
                },
            },
            {
                {
                    text = L("compatibility_probe"),
                    callback = function()
                        UIManager:close(dialog)
                        require("compat").run(self)
                    end,
                },
                {
                    text = L("full_rescan"),
                    callback = function()
                        UIManager:close(dialog)
                        self:scanLibrary(true)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
end

function LibraryX:addToMainMenu(menu_items)
    SettingsUI.bind(self)

    local in_reader = self.ui and self.ui.document ~= nil
    local parent_id = in_reader and "libraryx_reader" or "libraryx_tab"

    menu_items[parent_id] = {
        icon = "book.opened",
        text = L("libraryx"),
    }

    -- Keep ReaderUI and FileManager LibraryX tabs on one implementation.
    -- Their order tables both point at LibraryX.MENU_ORDER.
    menu_items.libraryx_open = {
        text = Icons.label(Icons.BOOK, L("open_libraryx")),
        callback = function() self:_openLibraryFromHostMenu() end,
    }
    menu_items.libraryx_last_book = {
        text = Icons.label(Icons.BOOK, L("open_last_book")),
        enabled_func = function() return self:getLastBookPath() ~= nil end,
        callback = function()
            if in_reader and self.ui and self.ui.menu
                    and self.ui.menu.onTapCloseMenu then
                self.ui.menu:onTapCloseMenu()
            end
            self:openLastBook()
        end,
    }
    menu_items.libraryx_favorites = {
        text = Icons.label(Icons.STAR, L("favorites")),
        callback = function()
            local ui = LibraryUI.new(self)
            ui:showFavorites("to_read")
        end,
    }
    menu_items.libraryx_folder = {
        text_func = function()
            local root = self:getLibraryRoot()
            return Icons.label(Icons.FOLDER,
                root and (L("library_folder") .. ": " .. root)
                or L("choose_library_folder"))
        end,
        callback = function() self:chooseLibraryRoot() end,
    }
    menu_items.libraryx_scan = {
        text = Icons.label(Icons.REFRESH, L("update_library")),
        callback = function() self:scanLibrary(false) end,
        separator = true,
    }
    menu_items.libraryx_settings = {
        text = Icons.label(Icons.SETTINGS, L("settings")),
        sub_item_table_func = function()
            return SettingsUI.menu().sub_item_table
        end,
        separator = true,
    }
    menu_items.libraryx_updates = {
        text_func = function()
            local available = Updater.getAvailableUpdate()
            local label = available
                and string.format(L("updates_available_short"), available)
                or L("settings_updates")
            return Icons.label(Icons.UPDATES, label)
        end,
        sub_item_table_func = SettingsUI.updatesMenu,
    }
    menu_items.libraryx_about = {
        text = Icons.label(Icons.INFO, L("about")),
        callback = SettingsUI.showAbout,
    }
    menu_items.libraryx_debug = {
        text = L("debug"),
        callback = function() self:showDebugMenu() end,
    }
end

return LibraryX
