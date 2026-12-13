local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog=require("ui/widget/inputdialog")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local Screen = require("device").screen
local Settings = require("libraryxsettings")
local L = require("libraryxi18n").t
local Icons = require("libraryxmenuicons")
local Updater = require("libraryxupdater")
local KOReaderMenu = require("libraryxkoreadermenu")
local Lifecycle = require("libraryxlifecycle")

local SettingsUI = {
    _plugin = nil,
}

function SettingsUI.bind(plugin)
    SettingsUI._plugin = plugin
end

local function refresh(touchmenu_instance)
    local plugin=SettingsUI._plugin
    if plugin and plugin.library_ui then plugin.library_ui:refreshRoot() end
    if touchmenu_instance and touchmenu_instance.updateItems then
        touchmenu_instance:updateItems()
    end
end

local function percentItem(label_key, setting_key, minv, maxv, default)
    return {
        text_func = function()
            return string.format("%s: %d%%", L(label_key), Settings.get(setting_key))
        end,
        keep_menu_open = true,
        callback = function(touchmenu_instance)
            UIManager:show(SpinWidget:new{
                value = Settings.get(setting_key),
                value_min = minv,
                value_max = maxv,
                value_step = 5,
                value_hold_step = 10,
                default_value = default,
                unit = "%",
                title_text = L(label_key),
                callback = function(spin)
                    Settings.set(setting_key, spin.value)
                    refresh(touchmenu_instance)
                end,
            })
        end,
    }
end

local function toggleItem(label_key, setting_key)
    return {
        text_func = function() return L(label_key) end,
        checked_func = function() return Settings.get(setting_key) end,
        keep_menu_open = true,
        callback = function(touchmenu_instance)
            Settings.set(setting_key, not Settings.get(setting_key))
            refresh(touchmenu_instance)
        end,
    }
end

local function enumItem(label,key,values)
    local children={}
    for _,v in ipairs(values) do
        local value=v
        children[#children+1]={text=tostring(value),radio=true,checked_func=function() return Settings.get(key)==value end,
            callback=function(menu) Settings.set(key,value);refresh(menu) end}
    end
    return {text_func=function() return L(label)..": "..tostring(Settings.get(key)) end,sub_item_table=children}
end
local function editText(title,get,set,menu)
    local dialog
    dialog=InputDialog:new{title=title,input=get(),buttons={{
        {text=L("cancel"),callback=function() UIManager:close(dialog) end},
        {text=L("done"),callback=function() set(dialog:getInputText());UIManager:close(dialog);refresh(menu) end},
    }}}
    Lifecycle.track(dialog);UIManager:show(dialog);dialog:onShowKeyboard()
end
local function categoryItems()
    local rows={}
    local repo=require("libraryrepo").new()
    for _,spec in ipairs(repo:listFavoriteCollections()) do
        local slug,label=spec.slug,spec.label
        local function name() return Settings.get("category_names")[slug] or L(label) end
        rows[#rows+1]={text_func=name,callback=function(menu)
            editText(L("rename_category"),name,function(value)
                local names=Settings.get("category_names");names[slug]=value;Settings.set("category_names",names)
            end,menu)
        end}
    end
    repo.storage:close()
    return rows
end

local function densityItems()
    local items = {
        {
            text_func = function() return L("density_auto") end,
            radio = true,
            checked_func = function() return Settings.get("list_density") == "auto" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                Settings.set("list_density", "auto")
                refresh(touchmenu_instance)
            end,
        },
    }
    for n = 3, 10 do
        local count = n
        items[#items + 1] = {
            text_func = function()
                return string.format(L("books_per_screen"), count)
            end,
            radio = true,
            checked_func = function() return Settings.get("list_density") == count end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                Settings.set("list_density", count)
                refresh(touchmenu_instance)
            end,
        }
    end
    return items
end

local function languageItems()
    local choices = {
        { value = "system", label = "language_system" },
        { value = "ru", label = "language_russian" },
        { value = "en", label = "language_english" },
    }
    local items = {}
    for _, choice in ipairs(choices) do
        local value, label = choice.value, choice.label
        items[#items + 1] = {
            text_func = function() return L(label) end,
            radio = true,
            checked_func = function() return Settings.language() == value end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                Settings.set("language", value)
                refresh(touchmenu_instance)
                UIManager:show(InfoMessage:new{
                    text = L("language_applies_next_open"),
                    timeout = 2,
                })
            end,
        }
    end
    return items
end

local function channelItems()
    return {
        {
            text = L("update_channel_beta"),
            radio = true,
            checked_func = function() return Settings.updateChannel() == "beta" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                Settings.set("update_channel", "beta")
                refresh(touchmenu_instance)
            end,
        },
        {
            text = L("update_channel_stable"),
            radio = true,
            checked_func = function() return Settings.updateChannel() == "stable" end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                Settings.set("update_channel", "stable")
                refresh(touchmenu_instance)
            end,
        },
    }
end

function SettingsUI.updatesMenu()
    return {
        {
            text_func = function()
                local current = Updater.getInstalledVersion()
                local available = Updater.getAvailableUpdate()
                if available then
                    return string.format(L("updates_available_short"), available)
                end
                return string.format(L("check_for_updates"), current)
            end,
            keep_menu_open = true,
            callback = function() Updater.check() end,
        },
        toggleItem("update_auto_check", "update_auto_check"),
        {
            text_func = function()
                local channel = Settings.updateChannel() == "stable"
                    and L("update_channel_stable")
                    or L("update_channel_beta")
                return L("update_channel") .. ": " .. channel
            end,
            sub_item_table = channelItems(),
        },
        {
            text = L("open_releases_page"),
            keep_menu_open = true,
            callback = function() Updater.openReleasesPage() end,
        },
    }
end

function SettingsUI.showAbout()
    UIManager:show(InfoMessage:new{
        text = string.format(
            "%s\n\n%s: %s\n%s\n%s",
            L("libraryx"),
            L("installed_version"), Updater.getInstalledVersion(),
            L("about_libraryx_text"),
            "https://github.com/genrudko/libraryx-plugin"),
    })
end

local function libraryItems()
    return {
        {
            text_func = function()
                local plugin = SettingsUI._plugin
                local root = plugin and plugin:getLibraryRoot()
                return root and (L("library_folder") .. ": " .. root)
                    or L("choose_library_folder")
            end,
            callback = function()
                local plugin = SettingsUI._plugin
                if plugin then plugin:chooseLibraryRoot() end
            end,
        },
    }
end

local function indexItems()
    return {
        toggleItem("scan_on_open", "scan_on_open"),
        toggleItem("scan_simple","scan_simple"),
        toggleItem("author_nickname","author_nickname"),
        toggleItem("scan_aliases","scan_aliases"),
        {text_func=function() return L("aliases_path")..": "..Settings.get("aliases_path") end,
            callback=function(menu) editText(L("aliases_path"),function() return Settings.get("aliases_path") end,
                function(v) Settings.set("aliases_path",v) end,menu) end},
        toggleItem("scan_hidden","scan_hidden"),
        toggleItem("scan_nomedia","scan_nomedia"),
        {text_func=function() return L("scan_exclude")..": "..Settings.get("scan_exclude") end,
            callback=function(menu) editText(L("scan_exclude"),function() return Settings.get("scan_exclude") end,
                function(v) Settings.set("scan_exclude",v) end,menu) end},
        {
            text = L("scan_now"),
            callback = function()
                local plugin = SettingsUI._plugin
                if plugin then plugin:scanLibrary(false) end
            end,
        },
        {
            text = L("full_rescan"),
            callback = function()
                local plugin = SettingsUI._plugin
                if plugin then plugin:scanLibrary(true) end
            end,
        },
    }
end

function SettingsUI.menu()
    return {
        text_func = function() return Icons.label(Icons.SETTINGS, L("settings")) end,
        sub_item_table = {
            {
                text = Icons.label(Icons.LIBRARY, L("settings_library")),
                sub_item_table = libraryItems(),
            },
            {
                text_func = function()
                    local available = Updater.getAvailableUpdate()
                    local label = available
                        and string.format(L("updates_available_short"), available)
                        or L("settings_updates")
                    return Icons.label(Icons.UPDATES, label)
                end,
                sub_item_table_func = SettingsUI.updatesMenu,
            },
            {
                text = Icons.label(Icons.LIST, L("settings_book_list")),
                sub_item_table = {
                    {
                        text_func = function()
                            local density = Settings.get("list_density")
                            local value = density == "auto"
                                and L("density_auto")
                                or string.format(L("books_per_screen"), density)
                            return L("list_density") .. ": " .. value
                        end,
                        sub_item_table = densityItems(),
                    },
                    percentItem("list_font_scale", "list_font_scale", 80, 120, 100),
                    toggleItem("show_genres", "list_show_genres"),
                    toggleItem("show_language", "list_show_language"),
                    toggleItem("show_series_index", "list_show_series_index"),
                    toggleItem("show_file_info", "list_show_file_info"),
                },
            },
            {
                text = Icons.label(Icons.PREVIEW, L("settings_book_details")),
                sub_item_table = {
                    percentItem("details_body_scale", "details_body_scale", 70, 130, 90),
                    percentItem("details_title_scale", "details_title_scale", 80, 130, 100),
                    percentItem("details_cover_scale", "details_cover_scale", 60, 110, 100),
                    toggleItem("show_genres", "details_show_genres"),
                    toggleItem("show_metadata", "details_show_metadata"),
                    toggleItem("show_path", "details_show_path"),
                },
            },
            {
                text = Icons.label(Icons.NAVIGATION, L("settings_navigation")),
                sub_item_table = {
                    toggleItem("show_alphabet", "show_alphabet"),
                    enumItem("first_letter_threshold","first_letter_threshold",{-1,512,2048,16384}),
                    enumItem("library_page_limit","library_page_limit",{50,100,250,500,1000}),
                    toggleItem("filter_list","filter_list"),
                    toggleItem("tap_read","tap_read"),
                    toggleItem("hide_duplicates","hide_duplicates"),
                    toggleItem("cyrillic_first","cyrillic_first"),
                    {text=L("rename_category"),sub_item_table_func=categoryItems},
                },
            },
            {
                text = Icons.label(Icons.DATABASE, L("settings_index")),
                sub_item_table = indexItems(),
            },
            {
                text_func = function()
                    local labels = {
                        system = L("language_system"),
                        ru = L("language_russian"),
                        en = L("language_english"),
                    }
                    return Icons.label(Icons.LANGUAGE,
                        L("settings_language") .. ": " .. labels[Settings.language()])
                end,
                sub_item_table = languageItems(),
            },
            {
                text = Icons.label(Icons.INFO, L("about")),
                callback = SettingsUI.showAbout,
            },
            {
                text = Icons.label(Icons.RESET, L("reset_settings")),
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    UIManager:show(ConfirmBox:new{
                        text = L("reset_settings_confirm"),
                        ok_text = L("reset"),
                        ok_callback = function()
                            Settings.resetAll()
                            refresh(touchmenu_instance)
                            UIManager:show(InfoMessage:new{
                                text = L("settings_reset_done"),
                                timeout = 2,
                            })
                        end,
                    })
                end,
            },
        },
    }
end

-- Reuse one settings model for both the host KOReader tab and LibraryX
-- standalone UI, but render standalone rows with the independent surface.
function SettingsUI.show(filemanager_menu, plugin)
    if plugin then SettingsUI.bind(plugin) end
    local Choice=require("libraryxchoices")
    local function open(title,source)
        local function rows()
            local out={}
            for _, item in ipairs(source() or {}) do
                local raw=item.text_func and item.text_func() or item.text or ""
                local text=raw:match("^.-  (.+)$") or raw
                local children=item.sub_item_table or item.sub_item_table_func
                local checked
                if item.checked_func then checked=item.checked_func()==true end
                out[#out+1]={text=text,checked=checked,radio=item.radio,
                    outline=children and "folder" or nil,keep_open=true,
                    action=function(view)
                        if children then
                            open(text,function()
                                return item.sub_item_table_func and item.sub_item_table_func() or item.sub_item_table
                            end)
                        elseif item.callback then item.callback(view) end
                    end}
            end
            return out
        end
        return Choice.show(title,nil,{factory=rows,host=filemanager_menu})
    end
    local root = SettingsUI.menu()
    local menu=open(L("settings"),function() return root.sub_item_table or {} end)
    Lifecycle.track(menu)
    return menu
end

return SettingsUI
