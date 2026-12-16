-- CrossReader zone controller, built for KOReader 90401167.
-- Opt-in: no gesture grabs, no settings changes until explicitly enabled.
local ButtonDialog = require("ui/widget/buttondialog")
local Device = require("device")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local logger = require("logger")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local CrossReaderZones = WidgetContainer:extend{
    name = "readerxzones",
    is_doc_only = true,
}

local function t(en,ru)
    local lang=G_reader_settings and G_reader_settings:readSetting("language") or "ru"
    return type(lang)=="string" and lang:sub(1,2):lower()=="ru" and ru or en
end

local ACTIONS = {
    { id = 1, label = t("Next page","Следующая страница"), short = "→" },
    { id = 2, label = t("Previous page","Предыдущая страница"), short = "←" },
    { id = 5, label = t("Main menu","Главное меню"), short = "☰" },
    { id = 16, label = t("Quick panel","Быстрая панель"), short = "▦" },
    { id = 17, label = t("Table of contents","Оглавление"), short = "≡" },
    { id = 18, label = t("Bookmarks and highlights","Закладки и выделения"), short = "★" },
    { id = 19, label = t("Reading settings","Настройки чтения"), short = "⚙" },
    { id = 20, label = t("Book information and status","Информация о книге"), short = "i" },
    { id = 21, label = t("ReaderX visual styles","Оформление ReaderX"), short = "Aa" },
    { id = 22, label = t("Library","Библиотека"), short = "▤" },
    { id = 23, label = t("Previous chapter","Предыдущая глава"), short = "⇤" },
    { id = 24, label = t("Next chapter","Следующая глава"), short = "⇥" },
    { id = 25, label = t("Back to previous location","К предыдущему месту"), short = "↶" },
    { id = 26, label = t("Forward to next location","К следующему месту"), short = "↷" },
    { id = 27, label = t("Add or remove page bookmark","Поставить/снять закладку"), short = "★" },
    { id = 28, label = t("Previous bookmark","Предыдущая закладка"), short = "⇤★" },
    { id = 29, label = t("Next bookmark","Следующая закладка"), short = "★⇥" },
    { id = 30, label = t("Search within book","Поиск по книге"), short = "⌕" },
    { id = 31, label = t("Go to page or percent","Перейти к странице/проценту"), short = "№" },
    { id = 0, label = t("No action","Нет действия"), short = "·" },
}

-- These are visible labels only. Dispatch stays on KOReader's existing
-- actions, which are strictly whitelisted in quick_menu.lua.
local QUICK_LABELS={
    previous_page={'←','←'},next_page={'→','→'},
    table_of_contents={'Contents','Оглавление'},
    bookmarks={'Bookmarks','Закладки'},
    library={'Library','Библиотека'},
    reading_settings={'Settings','Настройки'},
    book_status={'About book','О книге'},
    visual_styles={'Styles','Оформление'},
    main_menu={'Menu','Меню'},
    previous_chapter={'← Chapter','← Глава'},
    next_chapter={'Chapter →','Глава →'},
    history_back={'↶ Back','↶ Назад'},
    history_forward={'Forward ↷','Вперёд ↷'},
    bookmark_toggle={'★ Bookmark','★ Закладка'},
    bookmark_previous={'← Bookmark','← Закладка'},
    bookmark_next={'Bookmark →','Закладка →'},
    text_search={'Search','Поиск'},
    go_to_page={'Go to page','Перейти'},
    energy_sync_progress={'Wi-Fi → Push → Off','Wi-Fi → Отправить → Выкл.'},
    energy_sync_pull={'Wi-Fi → Pull → Off','Wi-Fi → Получить → Выкл.'},
    sync_settings={'Sync','Синхронизация'},
    backup_settings={'Backups','Резервные копии'},
}
-- Short glyphs use the same platform font as the tested tap-zone editor.
-- They remain plain text: no brittle, device-specific SVG glyph assets.
-- Original quick panel uses icons, not a labelled button dialog.
QUICK_LABELS.previous_chapter={'Previous chapter','Предыдущая глава'}
QUICK_LABELS.next_chapter={'Next chapter','Следующая глава'}
QUICK_LABELS.recent_books={'Recent books','Последние книги'}
QUICK_LABELS.rotate_left={'Rotate left','Повернуть влево'}
QUICK_LABELS.rotate_right={'Rotate right','Повернуть вправо'}
QUICK_LABELS.rotate_180={"Rotate 180°","Повернуть на 180°"}
QUICK_LABELS.night_mode={'Day/night','День/ночь'}
QUICK_LABELS.none={'No action','Нет действия'}
local EXTRA={
 first_page={"First page","Первая страница","GoToBeginning"},
 last_page={"Last page","Последняя страница","GoToEnd"},
 skim={"Browse pages","Листание книги","ShowSkimtoDialog"},
 book_map={"Book map","Карта книги","ShowBookMap"},
 book_info={"Book information","Сведения о книге","ShowBookInfo"},
 book_description={"Book description","Аннотация","ShowBookDescription"},
 dictionary={"Dictionary","Словарь","ShowDictionaryLookup"},
 frontlight={"Frontlight","Подсветка","ShowFlDialog"},
 light_toggle={"Toggle frontlight","Вкл./выкл. подсветку","ToggleFrontlight"},
 wifi_toggle={"Toggle Wi-Fi","Вкл./выкл. Wi-Fi","ToggleWifi"},
 full_refresh={"Full refresh","Обновить экран","FullRefresh"},
 font_bigger={"Larger text","Увеличить шрифт","IncreaseFontSize"},
 font_smaller={"Smaller text","Уменьшить шрифт","DecreaseFontSize"},
 orientation={"Toggle orientation","Сменить ориентацию","SwapRotation"},
 edit_panel={"Edit quick panel","Настроить быструю панель"},
 deluxe_push={"Deluxe-Sync: push position","Deluxe-Sync: отправить позицию","DeluxeSyncPushProgress"},
 deluxe_pull={"Deluxe-Sync: pull position","Deluxe-Sync: получить позицию","DeluxeSyncPullProgress"},
 deluxe_auto={"Deluxe-Sync: toggle auto-sync","Deluxe-Sync: переключить автосинхронизацию","DeluxeSyncToggleAutoSync"},
}
for a,v in pairs(EXTRA) do QUICK_LABELS[a]={v[1],v[2]} end
QUICK_LABELS.previous_page={"Previous page","Предыдущая страница"}
QUICK_LABELS.next_page={"Next page","Следующая страница"}
QUICK_LABELS.readerx_settings={"ReaderX settings","Настройки ReaderX"}
QUICK_LABELS.reading_modes={"Reading modes","Режимы чтения"}
QUICK_LABELS.current_series={"Current book series","Серия текущей книги"}
local function quick_label(action)
    local values=QUICK_LABELS[action]
    return values and t(values[1],values[2]) or '?'
end

local OVERRIDES = {
    "tap_forward", "tap_backward", "readermenu_tap", "readermenu_ext_tap",
    "readerconfigmenu_tap", "readerconfigmenu_ext_tap",
}

local function clone_reference(ref)
    local copy = { short = {}, long = {}, header = ref.header, status = ref.status }
    for i=1,9 do
        copy.short[i] = ref.short[i]
        copy.long[i] = ref.long[i]
    end
    return copy
end

function CrossReaderZones:init()
    self.zones = dofile(self.path .. "/tap_zones.lua")
    self.quick_model=dofile(self.path.."/quick_panel_model.lua")
    self.quick_menu=self.quick_model.normalize(G_reader_settings:readSetting("readerx_quick_panel_v3") or G_reader_settings:readSetting("readerx_quick_panel_v2"))
    self.profile = clone_reference(self.zones.ALREADER_REFERENCE)
    self.sizes=self.zones.normalizeSizes(G_reader_settings:readSetting("readerx_touch_zone_sizes"))
    local saved = G_reader_settings:readSetting("crossreader_zones_profile")
    -- Only known integer actions may be restored from untrusted/stale settings.
    if type(saved) == "table" and type(saved.short) == "table" then
        for i=1,9 do
            local n = saved.short[i]
            if type(n) == "number" and n == math.floor(n) and self.zones.COMMAND[n] then
                self.profile.short[i] = n
            end
        end
    end
    self.enabled = G_reader_settings:isTrue("crossreader_zones_enabled")
    local hold=G_reader_settings:readSetting("crossreader_energy_sync_hold_zone")
    self.hold_zone=type(hold)=='number' and hold>=1 and hold<=9 and
                   hold==math.floor(hold) and hold or 0
    logger.info("CrossReaderZones plugin initialized; enabled=" .. tostring(self.enabled))
end

function CrossReaderZones:_save()
    if self._registered then self:ensurePriority() end
    G_reader_settings:saveSetting("crossreader_zones_profile", self.profile)
    G_reader_settings:saveSetting("crossreader_zones_enabled", self.enabled)
    G_reader_settings:flush()
end

-- Some stock KOReader handlers (notably ReaderGoto and ReaderSearch)
-- perform an action but return nil. Touch zones must still consume a
-- configured action: otherwise a lower-priority tap handler opens a second
-- menu on top of the dialog.
function CrossReaderZones:_event(name,arg)
    self.ui:handleEvent(Event:new(name,arg))
    return true
end

function CrossReaderZones:_page(delta)
    return self:_event("GotoViewRel",delta)
end

-- Open another CrossReader plugin only when KOReader actually registered it.
-- Avoid dofile()-ing another plugin or replacing the stock reader modules.
function CrossReaderZones:_openVisualStyles()
    local styles=self.readerx and self.readerx.styles or (self.ui and self.ui.crossreaderstyles)
    if styles and type(styles.openEditor)=='function' then
        logger.info('CrossReaderZones visual styles registered reader module')
        styles:openEditor();return true
    end
    UIManager:show(InfoMessage:new{text=t(
        "Visual styling is unavailable in this reader session.",
        "Редактор оформления недоступен в этом сеансе чтения.")})
    return true
end

function CrossReaderZones:_openLibrary()
    local library=self.ui and self.ui.libraryx
    if library and type(library.openLibrary)=="function" then
        library:openLibrary();return true
    end
    library=self.ui and self.ui.crossreaderlibrary
    if library and type(library._showLibrary)=="function" then
        library:_showLibrary();return true
    end
    -- KOReader FileManager is the standalone fallback.
    return self:_event("Home")
end

-- Edit a popup without changing the native KOReader gesture hierarchy.
-- Long-press and hold gestures remain the reader's text selection.
function CrossReaderZones:_setQuickMenu(next)
    if not next then return false end
    self.quick_menu=self.quick_model.normalize(next)
    G_reader_settings:saveSetting("readerx_quick_panel_v3",self.quick_menu)
    G_reader_settings:flush()
    return true
end
function CrossReaderZones:settingsActions()
    return ACTIONS
end
function CrossReaderZones:settingsQuickLabel(action)
    return require("readerxactions").label(self.readerx,action) or quick_label(action)
end
function CrossReaderZones:_quickAvailable(action)
    local A=require("readerxactions")
    local native=tonumber(action:match("^native_slot_(%d)$"));local macro=tonumber(action:match("^macro_(%d)$"))
    if native then return A.nativeAvailable(self.readerx,native) end
    if macro then return A.canRunMacro(self.readerx,macro) end
    if action=="reading_modes" then return self.readerx~=nil end
    if action=="current_series" then return self.ui.libraryx and type(self.ui.libraryx.openCurrentSeries)=="function" end
    if action=="readerx_settings" or action=="edit_panel" then return self.readerx and self.readerx.openSettings~=nil end
    if (action=="sync_settings" or action=="backup_settings") and self.readerx and self.readerx.openSettings then return true end
    if action=="deluxe_push" or action=="deluxe_pull" or action=="deluxe_auto" then return require("readerxsync").available(self.ui,action) end
    if action=="none" then return false end
    if action=="frontlight" then return Device:hasFrontlight() or (self.readerx and self.readerx.android_bridge and self.readerx.android_bridge.isOnyx()) or false end
    if action=="light_toggle" then return Device:hasFrontlight() end
    if action=="wifi_toggle" then return Device:hasWifiToggle() end
    if action=="font_bigger" or action=="font_smaller" then return self.ui.rolling~=nil and self.ui.font~=nil end
    if action=="visual_styles" then return self.readerx and self.readerx.styles~=nil end
    if action=="energy_sync_pull" then return self.readerx and self.readerx.sync_bridge and self.readerx:canEnergySync() or false end
    if action=="energy_sync_progress" and self.readerx and self.readerx.sync_bridge then return self.readerx:canEnergySync() end
    if action=="sync_settings" or action=="backup_settings" or action=="energy_sync_progress" then
        local sync=self.ui.crossreadersync
        return sync~=nil and type(sync[action=="energy_sync_progress" and "_energy_sync_now" or "_openControlCenter"])=="function"
    end
    if action=="previous_chapter" or action=="next_chapter" then
        local toc=self.ui.toc
        local page=self.ui.rolling and self.ui.rolling.current_page or self.view.footer.pageno
        if not toc or not page then return false end
        local fn=action=="previous_chapter" and toc.getPreviousChapter or toc.getNextChapter
        return fn and fn(toc,page)~=nil
    end
    if action=="recent_books" then return self.ui.history~=nil end
    return true
end
function CrossReaderZones:_showQuickActionPicker(row,col,visual)
    local dialog
    local rows={}
    local function reopen()
        if visual then self:_quickPanel(nil,true) else self:_showQuickMenuEditor() end
    end
    local function finish(model)
        if not model then return end
        UIManager:close(dialog);self:_setQuickMenu(model);reopen()
    end
    rows[#rows+1]={
        {text=t("← Move","← Сдвинуть"),enabled=self.quick_model.move(self.quick_menu,row,col,-1)~=nil,callback=function()
            finish(self.quick_model.move(self.quick_menu,row,col,-1)) end},
        {text=t("Move →","Сдвинуть →"),enabled=self.quick_model.move(self.quick_menu,row,col,1)~=nil,callback=function()
            finish(self.quick_model.move(self.quick_menu,row,col,1)) end},
    }
    local function add(action)
        local current=self.quick_menu.rows[row][col]==action
        rows[#rows+1]={{text=quick_label(action)..(current and " ✓" or ""),
            callback=function() finish(self.quick_model.replace(self.quick_menu,row,col,action)) end}}
    end
    add("none")
    for _,action in ipairs(self.quick_model.actions) do add(action) end
    dialog=ButtonDialog:new{title=t("Button ","Кнопка ")..row.."."..col,
        buttons=rows,rows_per_page=7,width_factor=.94,
        tap_close_callback=reopen}
    UIManager:show(dialog)
    return true
end
function CrossReaderZones:_showQuickRow(row)
    local dialog
    local rows={}
    local function refresh(model)
        if not model then return end
        UIManager:close(dialog);self:_setQuickMenu(model);self:_showQuickRow(row)
    end
    for ci,action in ipairs(self.quick_menu.rows[row]) do
        local c=ci
        rows[#rows+1]={
            {text=ci..". "..quick_label(action),callback=function() UIManager:close(dialog);self:_showQuickActionPicker(row,c) end},
            {text="−",enabled=#self.quick_menu.rows[row]>1,callback=function()
                UIManager:close(dialog)
                UIManager:show(require("ui/widget/confirmbox"):new{
                    text=t("Remove this position?","Удалить эту позицию?").." "..quick_label(action),
                    ok_callback=function() self:_setQuickMenu(self.quick_model.removeCell(self.quick_menu,row,c));self:_showQuickRow(row) end,
                    cancel_callback=function() self:_showQuickRow(row) end})
            end},
        }
    end
    rows[#rows+1]={{text=t("+ Add position","+ Добавить позицию"),enabled=#self.quick_menu.rows[row]<self.quick_model.MAX_COLUMNS,
        callback=function() refresh(self.quick_model.addCell(self.quick_menu,row)) end}}
    rows[#rows+1]={{text=t("Remove row","Удалить ряд"),enabled=#self.quick_menu.rows>1,
        callback=function()
            UIManager:close(dialog)
            UIManager:show(require("ui/widget/confirmbox"):new{
                text=t("Remove this row and its positions?","Удалить ряд со всеми его позициями?"),
                ok_callback=function() self:_setQuickMenu(self.quick_model.removeRow(self.quick_menu,row));self:_showQuickMenuEditor() end,
                cancel_callback=function() self:_showQuickRow(row) end})
        end}}
    rows[#rows+1]={{text=t("Back to panel settings","К настройкам панели"),callback=function() UIManager:close(dialog);self:_showQuickMenuEditor() end}}
    dialog=ButtonDialog:new{title=t("Row ","Ряд ")..row,buttons=rows,width_factor=.94,rows_per_page=7}
    UIManager:show(dialog)
end
function CrossReaderZones:_showQuickMenuEditor()
    local dialog
    local rows={}
    local function refresh(model)
        UIManager:close(dialog)
        self:_setQuickMenu(model);self:_showQuickMenuEditor()
    end
    rows[#rows+1]={{text=t("Edit buttons on panel","Настроить кнопки на панели"),callback=function() UIManager:close(dialog);self:_quickPanel(nil,true) end}}
    for ri,row in ipairs(self.quick_menu.rows) do
        local r=ri
        rows[#rows+1]={{text=t("Row ","Ряд ")..ri..": "..#row..t(" positions"," поз."),callback=function()
            UIManager:close(dialog);self:_showQuickRow(r)
        end}}
    end
    rows[#rows+1]={{text=t("+ Add row","+ Добавить ряд"),enabled=#self.quick_menu.rows<self.quick_model.MAX_ROWS,
        callback=function() refresh(self.quick_model.addRow(self.quick_menu)) end}}
    local function numeric(key,label,lo,hi,unit)
        rows[#rows+1]={{text=label..": "..self.quick_menu[key]..unit,callback=function()
            UIManager:close(dialog)
            UIManager:show(require("ui/widget/spinwidget"):new{title_text=label,value=self.quick_menu[key],value_min=lo,value_max=hi,
                value_step=1,value_hold_step=5,precision="%d",unit=unit,ok_always_enabled=true,
                callback=function(w) self:_setQuickMenu(self.quick_model.set(self.quick_menu,key,w.value));self:_showQuickMenuEditor() end})
        end}}
    end
    numeric("size",t("Button size","Размер кнопок"),42,90,"")
    numeric("icon",t("Icon size","Размер иконок"),32,70,"%")
    local function cycle(key,label,values,labels)
        local current=self.quick_menu[key]
        local idx=1;for i,v in ipairs(values) do if v==current then idx=i end end
        rows[#rows+1]={{text=label..": "..labels[idx],callback=function()
            refresh(self.quick_model.set(self.quick_menu,key,values[idx%#values+1]))
        end}}
    end
    cycle("align",t("Row alignment","Выравнивание рядов"),{"left","center","right"},
        {t("Left","Слева"),t("Center","По центру"),t("Right","Справа")})
    cycle("anchor",t("Panel position","Положение панели"),{"tap","top","center","bottom"},
        {t("At tap","У касания"),t("Top","Сверху"),t("Center","По центру"),t("Bottom","Снизу")})
    rows[#rows+1]={{text=t("Retain empty positions","Сохранять пустые позиции")..(self.quick_menu.keep_empty and " ✓" or ""),
        callback=function() refresh(self.quick_model.set(self.quick_menu,"keep_empty",not self.quick_menu.keep_empty)) end}}
    rows[#rows+1]={{text=t("AlReaderX defaults","По умолчанию (AlReaderX)"),callback=function()
        UIManager:close(dialog)
        UIManager:show(require("ui/widget/confirmbox"):new{text=t("Restore original panel?","Восстановить стандартную раскладку?"),
            ok_callback=function() self:_setQuickMenu(self.quick_model.default());self:_showQuickMenuEditor() end,
            cancel_callback=function() self:_showQuickMenuEditor() end})
    end}}
    local old=G_reader_settings:readSetting("crossreader_quick_menu_v1")
    if type(old)=="table" then
        rows[#rows+1]={{text=t("Import old panel","Перенести старые кнопки"),callback=function()
            UIManager:close(dialog)
            local model,n=self.quick_model.fromLegacy(old)
            UIManager:show(require("ui/widget/confirmbox"):new{
                text=t("Replace panel? Original settings retained. Unfitted buttons: ","Заменить панель? Старые настройки сохранены. Не поместятся кнопок: ")..n,
                ok_callback=function() self:_setQuickMenu(model);self:_showQuickMenuEditor() end,
                cancel_callback=function() self:_showQuickMenuEditor() end})
        end}}
    end
    rows[#rows+1]={{text=t("Preview panel","Предпросмотр панели"),callback=function() UIManager:close(dialog);self:_quickPanel() end}}
    dialog=ButtonDialog:new{title=t("Quick panel settings","Настройки быстрой панели"),
        buttons=rows,width_factor=.94,rows_per_page=7}
    UIManager:show(dialog)
    return true
end
function CrossReaderZones:_quickPanel(pos,edit)
    local class=dofile(self.path.."/quick_panel.lua")
    local dialog=class:new{model=self.quick_model,config=self.quick_menu,path=self.path,anchor=pos,editing=edit,
        label=quick_label,available=function(a) return self:_quickAvailable(a) end,
        edit=function(row,col) self:_showQuickActionPicker(row,col,true) end,
        edit_close=function() self:_showQuickMenuEditor() end,
        dispatch=function(a) return self:_dispatch(a) end}
    UIManager:show(dialog)
    return true
end

function CrossReaderZones:_dispatch(action,pos)
    local A=require("readerxactions")
    local native=tonumber(action:match("^native_slot_(%d)$"));local macro=tonumber(action:match("^macro_(%d)$"))
    if native then return A.runNative(self.readerx,native) end
    if macro then return A.runMacro(self.readerx,macro) end
    if action=="reading_modes" and self.readerx then return self.readerx:openSettings("reading_modes") end
    if action=="current_series" and self.ui.libraryx and self.ui.libraryx.openCurrentSeries then return self.ui.libraryx:openCurrentSeries() end
    if self.readerx and self.readerx.openSettings then
        if action=="frontlight" and self.readerx.showLightDialog then return self.readerx:showLightDialog() end
        if action=="wifi_toggle" and self.readerx.toggleWifi then return self.readerx:toggleWifi() end
        if action=="readerx_settings" then return self.readerx:openSettings() end
        if action=="edit_panel" then return self.readerx:openSettings("quick") end
        if action=="sync_settings" then return self.readerx:openSettings("sync") end
        if action=="backup_settings" then return self.readerx:openSettings("full_backup") end
        if action=="visual_styles" then return self.readerx:openSettings("text") end
    end
    if action=="edit_panel" then return self:_showQuickMenuEditor() end
    if action=="font_bigger" or action=="font_smaller" then
        if not self:_quickAvailable(action) then return true end
        local size=self.ui.font.configurable.font_size
        return self:_event("SetFontSize",size+(action=="font_bigger" and 1 or -1))
    end
    if EXTRA[action] and EXTRA[action][3] then
        if not self:_quickAvailable(action) then return true end
        return self:_event(EXTRA[action][3])
    end
    if action=="recent_books" then return self:_event("ShowHist") end
    if action=="rotate_left" then return self:_event("IterateRotation",true) end
    if action=="rotate_right" then return self:_event("IterateRotation",false) end
    if action=="rotate_180" then
        if self.readerx and self.readerx.rotate180 then return self.readerx:rotate180() end
        return self:_event("InvertRotation")
    end
    if action=="night_mode" then return self:_event("ToggleNightMode") end
    if action == "sync_settings" or action == "backup_settings" then
        local sync=self.ui and self.ui.crossreadersync
        if sync and type(sync._openControlCenter)=='function' then
            -- The same hub is reachable from both shortcuts. No transfer or
            -- restore begins on opening the menu; each needs explicit input.
            sync:_openControlCenter(action=='backup_settings')
        else
            UIManager:show(InfoMessage:new{text=t(
                'CrossReader synchronization and backups are unavailable.',
                'Синхронизация и резервные копии CrossReader недоступны.')})
        end
        return true
    end
    if action == "energy_sync_pull" then
        return self.readerx and self.readerx:energySync("pull") or false
    end
    if action == "energy_sync_progress" then
        if self.readerx and self.readerx.sync_bridge then return self.readerx:energySync() end
        local sync=self.ui and self.ui.crossreadersync
        if sync and type(sync._energy_sync_now)=='function' then
            sync:_energy_sync_now()
        else
            UIManager:show(InfoMessage:new{text=t(
                'CrossReader progress synchronization is unavailable.',
                'Синхронизация прогресса CrossReader недоступна.')})
        end
        return true
    end
    if action == "next_page" then logger.info("CrossReaderZones action next_page"); return self:_page(1) end
    if action == "previous_page" then logger.info("CrossReaderZones action previous_page"); return self:_page(-1) end
    if action == "main_menu" then self.ui.menu:onPressMenu(); return true end
    if action == "quick_panel" then
        logger.info("CrossReaderZones reader action quick_panel")
        return self:_quickPanel(pos)
    end
    if action == "text_search" then
        logger.info("CrossReaderZones reader action text_search")
        return self:_event("ShowFulltextSearchInput")
    end
    if action == "go_to_page" then
        logger.info("CrossReaderZones reader action go_to_page")
        return self:_event("ShowGotoDialog")
    end
    if action == "bookmark_toggle" then
        logger.info("CrossReaderZones reader action bookmark_toggle")
        return self:_event("ToggleBookmark")
    end
    if action == "bookmark_previous" then
        logger.info("CrossReaderZones reader action bookmark_previous")
        return self:_event("GotoPreviousBookmarkFromPage")
    end
    if action == "bookmark_next" then
        logger.info("CrossReaderZones reader action bookmark_next")
        return self:_event("GotoNextBookmarkFromPage")
    end
    if action == "history_back" then
        logger.info("CrossReaderZones reader action history_back")
        return self:_event("GoBackLink",true)
    end
    if action == "history_forward" then
        logger.info("CrossReaderZones reader action history_forward")
        return self:_event("GoForwardLink",true)
    end
    if action == "previous_chapter" then
        logger.info("CrossReaderZones reader action previous_chapter")
        return self:_event("GotoPrevChapter")
    end
    if action == "next_chapter" then
        logger.info("CrossReaderZones reader action next_chapter")
        return self:_event("GotoNextChapter")
    end
    if action == "table_of_contents" then
        logger.info("CrossReaderZones reader action table_of_contents")
        return self:_event("ShowToc")
    end
    if action == "bookmarks" then
        logger.info("CrossReaderZones reader action bookmarks")
        return self:_event("ShowBookmark")
    end
    if action == "reading_settings" then
        logger.info("CrossReaderZones reader action reading_settings")
        return self:_event("ShowConfigMenu")
    end
    if action == "book_status" then
        logger.info("CrossReaderZones reader action book_status")
        return self:_event("ShowBookStatus")
    end
    if action == "library" then
        logger.info('CrossReaderZones reader action library')
        return self:_openLibrary()
    end
    if action == "visual_styles" then
        logger.info("CrossReaderZones reader action visual_styles")
        return self:_openVisualStyles()
    end
    -- Device-specific or sync actions remain unimplemented. Fail closed.
    return false
end

-- One explicitly chosen long-press zone may override KOReader's text
-- selection. Other 8 zones retain standard hold-to-select behavior.
-- This is opt-in independently of the short-tap grid.
function CrossReaderZones:_registerEnergyHold()
    if not self.ui.crossreadersync or self._energy_hold_registered or self.hold_zone==0 or
       not self.ui or not Device:isTouchDevice() then return end
    self.ui:registerTouchZones({
      {
        id="crossreader_energy_sync_hold",
        ges="hold",
        screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
        overrides={"readerhighlight_hold"},
        handler=function(gesture)
            self._energy_hold_consumed=false
            if self.hold_zone==0 or not gesture or not gesture.pos then return false end
            local pos=gesture.pos
            local zone=self.zones.zone(pos.x,pos.y,
                Device.screen:getWidth(),Device.screen:getHeight(),self.sizes)
            if self.readerx and self.readerx.active then
                local g=self.readerx:geometry()
                if pos.y<g.header or pos.y>=g.h-g.footer then return false end
            end
            if zone~=self.hold_zone then return false end
            self._energy_hold_consumed=true
            return self:_dispatch("energy_sync_progress")
        end,
      },
      {
        id="crossreader_energy_sync_hold_pan",
        ges="hold_pan",
        screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
        overrides={"readerhighlight_hold_pan"},
        handler=function()
            -- Prevent text highlight drag only when THIS hold launched sync.
            return self._energy_hold_consumed==true
        end,
      },
      {
        id="crossreader_energy_sync_hold_release",
        ges="hold_release",
        screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
        overrides={"readerhighlight_hold_release"},
        handler=function()
            if not self._energy_hold_consumed then return false end
            self._energy_hold_consumed=false
            return true
        end,
      },
    })
    self._energy_hold_registered=true
end
function CrossReaderZones:_showEnergyHoldPicker()
    local dialog
    local rows={{{text=t('Off (keep text selection everywhere)',
                          'Выключено (выделение текста везде)')..
                       (self.hold_zone==0 and ' ✓' or ''),
                 callback=function()
                    UIManager:close(dialog)
                    self.hold_zone=0
                    self._energy_hold_consumed=false
                    G_reader_settings:saveSetting(
                        'crossreader_energy_sync_hold_zone',0)
                    self:_showEditor()
                 end}}}
    for i=1,9 do
        local number=i
        rows[#rows+1]={{text=t('Hold in zone ','Удержание в зоне ')..
              tostring(i)..(self.hold_zone==i and ' ✓' or ''),
              callback=function()
                  UIManager:close(dialog)
                  self.hold_zone=number
                  G_reader_settings:saveSetting(
                      'crossreader_energy_sync_hold_zone',number)
                  self:_registerEnergyHold()
                  self:_showEditor()
              end}}
    end
    dialog=ButtonDialog:new{
      title=t('Long press: progress sync (replaces text selection in one zone)',
              'Долгое нажатие: синхронизация (заменяет выделение в одной зоне)'),
      buttons=rows,rows_per_page=7,
    }
    UIManager:show(dialog)
end

-- Explicit grid commands are independent of KOReader's switch for its own
-- default tap-to-turn handlers. Links, highlights and ReaderX panels still win.
function CrossReaderZones:_handleTap(ges)
    if not self.enabled or not self._priority_ok then return false end
    local pos=ges and ges.pos
    if not pos or not pos.x or not pos.y then return false end
    local w,h=Device.screen:getWidth(),Device.screen:getHeight()
    local zone=self.zones.zone(pos.x,pos.y,w,h,self.sizes)
    if not zone then return false end
    -- The footer's own exact hit area is handled at higher priority.
    -- Header, margins and blank space must not leak to native page turns.
    local result=self.zones.resolve(self.profile,pos.x,pos.y,w,h,"short",false,self.sizes)
    if result then self:_dispatch(result.action,pos) end
    -- Even an unavailable action must not accidentally turn a page.
    return true
end

local HIGHER={
    inertial_scrolling_tap=true,tap_link=true,readerhighlight_tap_select_mode=true,
    readerhighlight_tap=true,readerx_footer_tap=true,readerfooter_tap=true,
}
local GRID_ID="crossreader_tap_map"
function CrossReaderZones:ensurePriority()
    local ui=self.ui
    local own=ui._zones and ui._zones[GRID_ID]
    if not self._registered or not own or not self._handler then self._priority_ok=false;return false end
    own.handler=self._handler
    own.def.handler=self._handler
    -- Rebuild from the native graph on every registration or toggle.
    -- The enabled grid owns ordinary single taps, including native
    -- corner shortcuts. Links, highlights, and footer controls remain.
    local list={}
    if ui.touch_zone_dg and ui.touch_zone_dg.serialize then
        for _,id in ipairs(ui.touch_zone_dg:serialize()) do
            if ui._zones[id] then list[#list+1]=ui._zones[id] end
        end
    else list=ui._ordered_touch_zones or {} end
    if not self.enabled then
        ui._ordered_touch_zones=list
        self._priority_ok=true
        return true
    end
    local before,after={},{}
    local found=false
    for _,zone in ipairs(list) do
        local id=zone.def.id
        if id==GRID_ID then found=true
        elseif zone.def.ges~="tap" or HIGHER[id] then before[#before+1]=zone
        else after[#after+1]=zone end
    end
    if not found then self._priority_ok=false;return false end
    before[#before+1]=own
    for _,zone in ipairs(after) do before[#before+1]=zone end
    ui._ordered_touch_zones=before
    self._priority_ok=true
    return true
end
function CrossReaderZones:_watchRegistrations()
    if self._registration_wrappers then return end
    local me,ui=self,self.ui
    self._registration_wrappers={}
    for _,name in ipairs{"registerTouchZones","unRegisterTouchZones"} do
        local original=ui[name]
        if type(original)=="function" then
            local raw=rawget(ui,name)
            local wrapper=function(owner,...)
                local a,b,c=original(owner,...)
                if me._registered then me:ensurePriority() end
                return a,b,c
            end
            self._registration_wrappers[name]={raw=raw,wrapper=wrapper}
            ui[name]=wrapper
        end
    end
end
function CrossReaderZones:close()
    self._registered=false
    self._priority_ok=false
    for name,p in pairs(self._registration_wrappers or {}) do
        if self.ui[name]==p.wrapper then self.ui[name]=p.raw end
    end
    self._registration_wrappers=nil
end
function CrossReaderZones:onReaderReady()
    if not Device:isTouchDevice() then return end
    self:_registerEnergyHold()
    if not self._registered then
        self._handler=function(ges) return self:_handleTap(ges) end
        self.ui:registerTouchZones({{
            id=GRID_ID,ges="tap",
            screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
            handler=self._handler,
        }})
        self._registered=true
        self:_watchRegistrations()
    end
    self:ensurePriority()
    logger.info("ReaderX touch grid; enabled="..tostring(self.enabled).."; priority="..tostring(self._priority_ok))
end

function CrossReaderZones:_actionName(raw_id)
    for _, a in ipairs(ACTIONS) do
        if a.id == raw_id then return a.label end
    end
    return t("Unsupported action","Неподдерживаемое действие")
end

function CrossReaderZones:_shortActionName(raw_id)
    for _, a in ipairs(ACTIONS) do
        if a.id == raw_id then return a.short end
    end
    return "?"
end

function CrossReaderZones:_showActionPicker(index)
    local dialog
    local buttons = {}
    for _, a in ipairs(ACTIONS) do
        local entry = a
        table.insert(buttons, {{
            text = entry.label..(self.profile.short[index]==entry.id and " ✓" or ""),
            callback = function()
                UIManager:close(dialog)
                self.profile.short[index] = entry.id
                self:_save()
                self:_showEditor()
            end,
        }})
    end
    dialog = ButtonDialog:new{
        title = t("Short tap: choose action","Короткое касание: действие"),
        buttons = buttons,rows_per_page=7,
    }
    UIManager:show(dialog)
end

function CrossReaderZones:_setSizes(sizes)
    if not sizes then return false end
    self.sizes=self.zones.normalizeSizes(sizes)
    G_reader_settings:saveSetting("readerx_touch_zone_sizes",self.sizes)
    G_reader_settings:flush()
    return true
end
function CrossReaderZones:_showZonePreview(test)
    local class=dofile(self.path.."/zone_preview.lua")
    local g=self.readerx and self.readerx.active and self.readerx:geometry()
    UIManager:show(class:new{
        model=self.zones,sizes=self.sizes,
        header=0,footer=g and g.footer_content or 0,bottom_edge=g and g.bottom_edge or 0,test=test,
        title=t("Tap zones: actual screen proportions","Зоны касания: пропорции экрана"),
        hint=test and t("Tap to test. Hold to exit.","Тап — проверка. Удержание — выход.") or t("Tap a zone to assign. Links and footer controls retain priority.","Касание зоны — назначение. Ссылки и нижняя панель приоритетны."),
        action_name=function(i) return self:_actionName(self.profile.short[i]) end,
        blocked=t("ReaderX bar","Панель ReaderX"),
        label=function(i) return self:_shortActionName(self.profile.short[i]) end,
        choose=function(i) self:_showActionPicker(i) end,
        back=function() self:_showZoneSizes() end,
    })
end
function CrossReaderZones:_showZoneSizes()
    local dialog
    local buttons={}
    local function pct(v)
        if v==math.floor(v) then return tostring(v).."%" end
        return string.format("%.1f%%",v)
    end
    local function edge(k,label)
        buttons[#buttons+1]={{text=label..": "..pct(self.sizes[k]),callback=function()
            UIManager:close(dialog)
            local max=math.floor(100-self.zones.MIN_CENTER-self.sizes[self.zones.OPPOSITE[k]])
            local min=self.zones.MIN_EDGE
            UIManager:show(require("ui/widget/spinwidget"):new{
                title_text=label,value=math.min(max,math.floor(self.sizes[k]+.5)),
                value_min=min,value_max=max,value_step=1,value_hold_step=5,precision="%d",unit="%",
                ok_always_enabled=true,width_factor=.86,
                info_text=t("Percent of screen. Center at least 10%. Links and footer controls retain priority.","Процент экрана. Центр — не менее 10%. Ссылки и нижняя панель имеют приоритет."),
                callback=function(w)
                    self:_setSizes(self.zones.setSize(self.sizes,k,w.value))
                    UIManager:nextTick(function() self:_showZoneSizes() end)
                end,
                cancel_callback=function() UIManager:nextTick(function() self:_showZoneSizes() end) end,
            })
        end}}
    end
    edge("left",t("Left column","Левый столбец"))
    edge("right",t("Right column","Правый столбец"))
    edge("top",t("Top row","Верхний ряд"))
    edge("bottom",t("Bottom row","Нижний ряд"))
    buttons[#buttons+1]={{text=t("Center","Центр")..": "..pct(100-self.sizes.left-self.sizes.right).." × "..pct(100-self.sizes.top-self.sizes.bottom),
        enabled=false}}
    buttons[#buttons+1]={{text=t("Show zone diagram","Показать схему зон"),
        callback=function() UIManager:close(dialog);self:_showZonePreview() end}}
    buttons[#buttons+1]={{text=t("Test taps full screen","Проверить тапы на весь экран"),
        callback=function() UIManager:close(dialog);self:_showZonePreview(true) end}}
    buttons[#buttons+1]={{text=t("Equal thirds (reset sizes)","Равные трети (сброс размеров)"),
        callback=function()
            UIManager:close(dialog);self:_setSizes(self.zones.DEFAULT_SIZES);self:_showZoneSizes()
        end}}
    buttons[#buttons+1]={{text=t("Back to assignments","К назначениям зон"),
        callback=function() UIManager:close(dialog);self:_showEditor() end}}
    dialog=ButtonDialog:new{
        title=t("Tap zone sizes","Размеры зон касания"),
        width_factor=.95,buttons=buttons,rows_per_page=8,
    }
    UIManager:show(dialog)
end

function CrossReaderZones:_showEditor()
    local dialog
    local buttons = {}
    for row=0,2 do
        local cells = {}
        for col=1,3 do
            local index = row*3 + col
            cells[#cells+1] = {
                text = string.format("%d %s", index, self:_shortActionName(self.profile.short[index])),
                callback = function()
                    UIManager:close(dialog)
                    self:_showActionPicker(index)
                end,
            }
        end
        buttons[#buttons+1] = cells
    end
    buttons[#buttons+1]={{
        text=t("Zone sizes and diagram","Размеры зон и схема"),
        callback=function() UIManager:close(dialog);self:_showZoneSizes() end,
    }}
    buttons[#buttons+1] = {{
        text = self.enabled and _("Disable touch grid") or _("Enable touch grid"),
        callback = function()
            UIManager:close(dialog)
            if not self._registered and not Device:isTouchDevice() then
                UIManager:show(InfoMessage:new{ text = _("This device has no touchscreen.") })
                return
            end
            self.enabled = not self.enabled
            self:ensurePriority()
            self:_save()
            self:_showEditor()
        end,
    }}
    if self.ui.crossreadersync then
    buttons[#buttons+1]={{
        text=self.hold_zone==0 and
              t("Long press: text selection (configure sync)",
                "Удержание: выделение (настроить синхр.)")
            or t("Long press: sync in zone ","Удержание: синхр. в зоне ")..
               tostring(self.hold_zone),
        callback=function()
            UIManager:close(dialog)
            self:_showEnergyHoldPicker()
        end,
    }}
    end
    dialog = ButtonDialog:new{
        title=t("ReaderX: short tap zones (3 × 3)",
                "ReaderX: короткие касания (3 × 3)"),
        width_factor=0.95,buttons=buttons,rows_per_page=5,
    }
    UIManager:show(dialog)
end

return CrossReaderZones
