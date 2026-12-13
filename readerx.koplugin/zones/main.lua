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
    { id = 1, label = _("Next page"), short = "→" },
    { id = 2, label = _("Previous page"), short = "←" },
    { id = 5, label = _("Main menu"), short = "☰" },
    { id = 16, label = _("Quick panel"), short = "▦" },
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
    { id = 0, label = _("No action"), short = "·" },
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
    energy_sync_progress={'Wi-Fi → Sync → Off','Wi-Fi → Синхр. → Выкл.'},
    sync_settings={'Sync','Синхронизация'},
    backup_settings={'Backups','Резервные копии'},
}
-- Short glyphs use the same platform font as the tested tap-zone editor.
-- They remain plain text: no brittle, device-specific SVG glyph assets.
local QUICK_SYMBOLS={
    previous_page='←',next_page='→',
    previous_chapter='⇤',next_chapter='⇥',
    table_of_contents='≡',bookmarks='★',
    bookmark_toggle='★+',bookmark_previous='⇤★',bookmark_next='★⇥',
    library='▤',reading_settings='⚙',book_status='ⓘ',
    visual_styles='Aa',main_menu='☰',
    history_back='↶',history_forward='↷',
    text_search='⌕',go_to_page='№',energy_sync_progress='⇄',
    sync_settings='⇅',backup_settings='▣',
}

local QUICK_ORDER={
    'previous_page','next_page','previous_chapter','next_chapter',
    'table_of_contents','bookmarks','bookmark_toggle',
    'bookmark_previous','bookmark_next','text_search','go_to_page',
    'history_back','history_forward','reading_settings','visual_styles',
    'book_status','library','main_menu','energy_sync_progress',
    'sync_settings','backup_settings',
}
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
    self.quick_model=dofile(self.path .. "/quick_menu.lua")
    self.quick_menu=self.quick_model.normalize(
        G_reader_settings:readSetting("crossreader_quick_menu_v1"))
    self.profile = clone_reference(self.zones.ALREADER_REFERENCE)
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
    G_reader_settings:saveSetting("crossreader_quick_menu_v1",self.quick_menu)
    logger.info('CrossReaderZones quick menu layout saved; buttons='..
                self.quick_model.count(self.quick_menu))
    return true
end

function CrossReaderZones:_showQuickActionPicker(row,col,mode)
    logger.info('CrossReaderZones quick menu edit button '..row..'.'..col)
    -- mode=nil means replace the tapped slot; "after" inserts to its right;
    -- "row" appends a fresh row. All edits immediately persist.
    local dialog
    local rows={}
    local function finish(next)
        if dialog then UIManager:close(dialog) end
        if next then self:_setQuickMenu(next) end
        self:_showQuickMenuEditor()
    end
    if not mode then
        rows[#rows+1]={
            {text=t('← Earlier','← Раньше'),callback=function()
                finish(self.quick_model.move(self.quick_menu,row,col,-1))
            end},
            {text=t('Later →','Позже →'),callback=function()
                finish(self.quick_model.move(self.quick_menu,row,col,1))
            end},
        }
        rows[#rows+1]={{
            text=t('Remove button','Удалить кнопку'),
            callback=function()
                finish(self.quick_model.remove(self.quick_menu,row,col))
            end,
        }}
        if #self.quick_menu.rows[row]<self.quick_model.MAX_COLUMNS then
            rows[#rows+1]={{
                text=t('Insert another button →','Добавить кнопку справа →'),
                callback=function()
                    UIManager:close(dialog)
                    self:_showQuickActionPicker(row,col,'after')
                end,
            }}
        end
    end
    for _,action in ipairs(QUICK_ORDER) do
        local name=action
        local mark=(not mode and self.quick_menu.rows[row][col]==name)
                   and ' ✓' or ''
        if self.ui.crossreadersync or (name~="energy_sync_progress" and name~="sync_settings" and name~="backup_settings") then
        rows[#rows+1]={{
            text=quick_label(name)..mark,
            callback=function()
                local next
                if mode=='after' then
                    next=self.quick_model.insert_after(self.quick_menu,row,col,name)
                elseif mode=='row' then
                    next=self.quick_model.append_row(self.quick_menu,name)
                else
                    next=self.quick_model.replace(self.quick_menu,row,col,name)
                end
                finish(next)
            end,
        }}
        end
    end
    dialog=ButtonDialog:new{
        title=mode=='row' and t('New quick menu row','Новая строка меню')
            or t('Choose a popup button','Выбрать кнопку меню'),
        buttons=rows,rows_per_page=7,width_factor=0.94,
    }
    UIManager:show(dialog)
    return true
end

function CrossReaderZones:_showQuickMenuEditor()
    local dialog
    local buttons={}
    for row_num,row in ipairs(self.quick_menu.rows) do
        local cells={}
        for col,action in ipairs(row) do
            local r,c=row_num,col
            cells[#cells+1]={
                text=quick_label(action),
                callback=function()
                    UIManager:close(dialog)
                    self:_showQuickActionPicker(r,c)
                end,
            }
        end
        buttons[#buttons+1]=cells
    end
    local controls={}
    if #self.quick_menu.rows<self.quick_model.MAX_ROWS then
        controls[#controls+1]={
            text=t('+ Add row','+ Добавить строку'),
            callback=function()
                UIManager:close(dialog)
                self:_showQuickActionPicker(0,0,'row')
            end,
        }
    end
    controls[#controls+1]={
        text=self.quick_menu.mode=='symbols'
            and t('Labels','Подписи')
            or t('Symbols','Значки'),
        callback=function()
            UIManager:close(dialog)
            local mode=self.quick_menu.mode=='symbols' and 'labels' or 'symbols'
            self:_setQuickMenu(self.quick_model.set_mode(self.quick_menu,mode))
            self:_showQuickMenuEditor()
        end,
    }
    controls[#controls+1]={
        text=t('Default layout','По умолчанию'),
        callback=function()
            UIManager:close(dialog)
            self:_setQuickMenu(self.quick_model.default())
            self:_showQuickMenuEditor()
        end,
    }
    buttons[#buttons+1]=controls
    buttons[#buttons+1]={{
        text=t('Done · open menu','Готово · открыть меню'),
        callback=function()
            UIManager:close(dialog)
            self:_quickPanel()
        end,
    }}
    dialog=ButtonDialog:new{
        title=t('Customize popup buttons','Настройка всплывающих кнопок'),
        buttons=buttons,width_factor=0.96,rows_per_page=7,
    }
    UIManager:show(dialog)
    return true
end

function CrossReaderZones:_quickPanel()
    local dialog
    local rows={}
    local compact=self.quick_menu.mode=='symbols'
    local function button(action,row,col)
        return {
            text=compact and QUICK_SYMBOLS[action] or quick_label(action),
            font_size=compact and 28 or nil,
            callback=function()
                UIManager:close(dialog)
                self:_dispatch(action)
            end,
            -- Only hold on a floating BUTTON is intercepted for editing.
            -- Long-pressing the BOOK remains KOReader's native selection.
            hold_callback=function()
                UIManager:close(dialog)
                self:_showQuickActionPicker(row,col)
            end,
        }
    end
    for ri,actions in ipairs(self.quick_menu.rows) do
        local cells={}
        for ci,action in ipairs(actions) do
            if self.ui.crossreadersync or (action~="energy_sync_progress" and action~="sync_settings" and action~="backup_settings") then
                cells[#cells+1]=button(action,ri,ci)
            end
        end
        if #cells>0 then rows[#rows+1]=cells end
    end
    local settings={
        text=t('⚙ Edit','⚙ Кнопки'),
        callback=function()
            UIManager:close(dialog)
            self:_showQuickMenuEditor()
        end,
    }
    -- The stock six-row layout has two buttons in its last row. Place the
    -- gear beside them without increasing the modal height on small readers.
    local last=rows[#rows]
    if last and #last<3 then
        last[#last+1]=settings
    else
        rows[#rows+1]={settings}
    end
    dialog=ButtonDialog:new{
        title=compact and t('Quick actions','Быстрые действия')
            or t('ReaderX · Quick actions','ReaderX · Быстрые действия'),
        buttons=rows,width_factor=compact and 0.74 or 0.96,rows_per_page=7,
    }
    UIManager:show(dialog)
    return true
end

function CrossReaderZones:_dispatch(action)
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
    if action == "energy_sync_progress" then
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
        return self:_quickPanel()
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
                Device.screen:getWidth(),Device.screen:getHeight())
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
    if self.readerx and self.readerx.active then
        local g=self.readerx:geometry()
        if pos.y<g.header or pos.y>=h-g.footer then return false end
    end
    local zone=self.zones.zone(pos.x,pos.y,w,h)
    if not zone then return false end
    -- No action means an intentionally inert cell, not a native page turn.
    if self.profile.short[zone]==0 then return true end
    local result=self.zones.resolve(self.profile,pos.x,pos.y,w,h,"short",false)
    return result and self:_dispatch(result.action) or false
end

function CrossReaderZones:ensurePriority()
    local ui=self.ui
    local graph=ui.touch_zone_dg
    local id="crossreader_tap_map"
    if not self._registered or not ui._zones or not ui._zones[id] then return false end
    local higher={"inertial_scrolling_tap","tap_link","readerhighlight_tap_select_mode",
        "readerhighlight_tap","readerx_footer_tap","readerfooter_tap"}
    -- Dependencies are per live ReaderUI, not changes to global classes.
    -- The documented registerTouchZones API only expresses lower-priority
    -- zones; use its own graph to express the corresponding upper boundary.
    if graph and graph.addNodeDep and graph.serialize then
        for _,name in ipairs(higher) do
            if ui._zones[name] then graph:addNodeDep(id,name) end
        end
        local ordered={}
        for _,name in ipairs(graph:serialize()) do
            if ui._zones[name] then ordered[#ordered+1]=ui._zones[name] end
        end
        ui._ordered_touch_zones=ordered
    end
    local positions={}
    for i,zone in ipairs(ui._ordered_touch_zones or {}) do positions[zone.def.id]=i end
    local ours=positions[id]
    local ok=ours~=nil
    for _,name in ipairs(higher) do
        if positions[name] and (not ours or positions[name]>=ours) then ok=false end
    end
    for _,name in ipairs(OVERRIDES) do
        if positions[name] and (not ours or positions[name]<=ours) then ok=false end
    end
    self._priority_ok=ok
    if not ok then
        -- Do not erase the user's saved enable flag on incompatible host order.
        logger.warn("ReaderX tap grid: incompatible gesture priority; using native controls")
    end
    return ok
end
function CrossReaderZones:onReaderReady()
    if not Device:isTouchDevice() then return end
    self:_registerEnergyHold()
    if not self._registered then
        self.ui:registerTouchZones({{
            id="crossreader_tap_map",ges="tap",
            screen_zone={ratio_x=0,ratio_y=0,ratio_w=1,ratio_h=1},
            overrides=OVERRIDES,
            handler=function(ges) return self:_handleTap(ges) end,
        }})
        self._registered=true
    end
    self:ensurePriority()
    logger.info("ReaderX touch grid; enabled="..tostring(self.enabled).."; priority="..tostring(self._priority_ok))
end

function CrossReaderZones:_actionName(raw_id)
    for _, a in ipairs(ACTIONS) do
        if a.id == raw_id then return a.label end
    end
    return _("Other")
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
