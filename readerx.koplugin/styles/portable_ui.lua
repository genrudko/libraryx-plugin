-- Manual backup/restore of device-independent visual preferences in CRPREF1.
-- No remote execution, no network, no secret token/identity in payload.
local ROOT=assert(debug.getinfo(1,'S').source:match('^@(.+)/portable_ui%.lua$'))
local Capsule=dofile(ROOT..'/settings_capsule.lua')
local FS=dofile(ROOT..'/settings_capsule_file.lua')
local Named=dofile(ROOT..'/named_library.lua')
local Profiles=dofile(ROOT..'/style_profiles.lua')
local P={}
local function tr(en,ru)
    local lang=G_reader_settings and G_reader_settings:readSetting('language') or 'ru'
    return type(lang)=='string' and lang:sub(1,2):lower()=='ru' and ru or en
end
local function notify(msg)
    local UIManager=require('ui/uimanager')
    local Info=require('ui/widget/infomessage')
    UIManager:show(Info:new{text=msg})
end
local function refresh(owner)
    local rx=owner.readerx
    if rx and rx.settings_controller then rx.settings_controller:refresh() end
end
local function same(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k,v in pairs(b) do if a[k]==nil and v~=nil then return false end end
    return true
end
local function dir()
    return require('datastorage'):getSettingsDir()
end
local function grid()
    local raw=G_reader_settings and
        G_reader_settings:readSetting('crossreader_zones_profile')
    if type(raw)~='table' or type(raw.short)~='table' then return nil end
    local small={short=Profiles.copy(raw.short)}
    local stub=Capsule.make(nil,Named.empty(),small)
    if not stub then return nil end
    return small
end
local function current(owner)
    if not owner.named_profiles then return nil end
    return Capsule.make(owner.global_profile,owner.named_profiles,grid())
end
function P.export(owner)
    local snapshot=current(owner)
    if not snapshot then
        return nil,'named profiles not safe to export'
    end
    local ok,name,size,fat,folder=pcall(FS.create,dir(),snapshot)
    if not ok or not name then
        local reason=tostring(ok and size or name)
        require('logger').warn('ReaderX archive export failed:',reason)
        notify(tr('Could not create settings archive.', 'Не удалось создать архив настроек.')..
            '\n\n'..reason)
        return nil,reason
    end
    notify(tr('CRPREF1 archive created:', 'Архив CRPREF1 создан:')..
        '\n'..folder..'/'..name..'\n\n'..
        (fat and tr('Storage does not guarantee per-file privacy. The archive contains no credentials.',
            'Накопитель: индивидуальные права доступа не гарантируются. Архив не содержит учётных данных.')
        or tr('Local file with restricted permissions. Not encrypted.',
            'Локальный файл с ограниченными правами доступа. Не зашифрован.')))
    return name
end
local function backup(owner)
    local snapshot=current(owner)
    if not snapshot then return nil,'unsafe current style state' end
    local ok,filename,reason=pcall(FS.create,dir(),snapshot)
    if not ok or not filename then
        require('logger').warn('ReaderX archive backup failed:',tostring(ok and reason or filename))
        return nil,'could not make pre-import backup'
    end
    return filename
end
function P.plan_named(owner,incoming,choices)
    if not owner.named_profiles or not incoming then
        return nil,'named profiles unavailable'
    end
    return Named.merge(owner.named_profiles,incoming.named_styles,choices)
end
local function confirm_merge(owner,filename,archive,choices,original)
    local UIManager=require('ui/uimanager')
    local ConfirmBox=require('ui/widget/confirmbox')
    local plan=P.plan_named(owner,archive,choices)
    if not plan or plan.unresolved~=0 then return end
    local changes=plan.added+plan.overwritten
    if changes==0 then
        notify(tr('No named styles need updating.',
                  'Нет именованных профилей для обновления.'))
        return
    end
    UIManager:show(ConfirmBox:new{
        text=tr('Import named styles? New: ','Импортировать профили? Новых: ')..
            plan.added..tr(', replace: ', ', заменить: ')..
            plan.overwritten..tr(
                '. A complete local settings backup is required before changing existing data.',
                '. Перед изменением будет сделана полная резервная копия настроек.'),
        ok_text=tr('Import','Импорт'),
        ok_callback=function()
            if not same(owner.named_profiles,original) then
                return notify(tr('Profiles changed after preview. Cancelled.',
                    'Профили изменились после предпросмотра. Импорт отменён.'))
            end
            local ok,reloaded=pcall(FS.read,dir(),filename)
            if not ok or not reloaded or
                not same(reloaded,archive) then
                return notify(tr('Archive changed or cannot be verified.',
                    'Архив изменился или не прошёл проверку.'))
            end
            local fresh=P.plan_named(owner,reloaded,choices)
            if not fresh or fresh.unresolved~=0 or
                not same(fresh.updated,plan.updated) then
                return notify(tr('Named profiles changed. No settings overwritten.',
                    'Профили изменились. Импорт отменён.'))
            end
            local saved=backup(owner)
            if not saved then
                return notify(tr('Cannot back up settings; import cancelled.',
                    'Не удалось сохранить резервную копию; импорт отменён.'))
            end
            local done=owner.named_ui.persist(owner,fresh.updated)
            if done then refresh(owner) end
            notify(done and tr(
                'Named styles imported and verified on disk. Previous settings saved in ',
                'Именованные профили импортированы и проверены. Исходные настройки сохранены в ')..
                saved or tr('Settings import failed; previous profiles retained.',
                          'Импорт не подтверждён. Прежние профили сохранены.'))
        end,
    })
end
local function choose_conflict(owner,filename,archive,conflicts,index,choices,original)
    local entry=conflicts[index]
    if not entry then
        return confirm_merge(owner,filename,archive,choices,original)
    end
    local UIManager=require('ui/uimanager')
    local ConfirmBox=require('ui/widget/confirmbox')
    local size1=entry.local_profile.heading.size
    local size2=entry.incoming_profile.heading.size
    UIManager:show(ConfirmBox:new{
        text=tr('Named style conflict: ','Конфликт профиля: ')..entry.name..
            '\\n'..tr('Local title size: ','Свои заголовки: ')..size1..'%'..
            '\\n'..tr('Imported title size: ','Из архива: ')..size2..'%'..
            '\\n'..tr('Choose which named preset to keep.',
                     'Выберите, какую редакцию профиля оставить.'),
        cancel_text=tr('Keep local','Оставить свой'),
        ok_text=tr('Use imported','Из архива'),
        cancel_callback=function()
            choices[entry.name]='keep'
            choose_conflict(owner,filename,archive,conflicts,index+1,choices,original)
        end,
        ok_callback=function()
            choices[entry.name]='incoming'
            choose_conflict(owner,filename,archive,conflicts,index+1,choices,original)
        end,
    })
end
function P.import_named(owner,filename,archive)
    local planned=P.plan_named(owner,archive)
    if not planned then
        return notify(tr('Named profiles are invalid.',
                          'Именованные профили не прошли проверку.'))
    end
    local before=Profiles.copy(owner.named_profiles)
    if planned.unresolved>0 then
        choose_conflict(owner,filename,archive,planned.conflicts,1,{},before)
    else
        confirm_merge(owner,filename,archive,{},before)
    end
end
function P.preview_global(owner,profile)
    if not profile then
        return notify(tr('This archive has no global visual styling.',
                         'В архиве нет глобального оформления.'))
    end
    local fonts=owner.named_ui.available_fonts(profile)
    if not fonts then
        return notify(tr(
            'A required font is not installed. No silent substitution.',
            'Необходимый шрифт не установлен. Автоматическая подмена запрещена.'))
    end
    if owner:_update(profile) then
        refresh(owner)
        notify(tr(
            'Global style is in preview only. To keep it, use Save as global default.',
            'Общий стиль применён только для предпросмотра. Для сохранения выберите «Сохранить для всех книг».'))
        return true
    end
    return false
end
function P.import_zones(owner,zones,filename,previewed_archive)
    if not zones then return notify(tr(
        'Archive contains no supported 3×3 tap grid.',
        'В архиве нет поддерживаемой схемы касаний 3×3.')) end
    local UIManager=require('ui/uimanager')
    local ConfirmBox=require('ui/widget/confirmbox')
    UIManager:show(ConfirmBox:new{
        text=tr(
            'Replace nine short-tap actions? Longer gestures, device-specific actions and the enabled/disabled switch are NOT changed. The new grid loads when the book is reopened.',
            'Заменить девять действий коротких касаний? Долгие касания, аппаратные команды и состояние включения НЕ меняются. Новая схема загрузится при повторном открытии книги.'),
        ok_text=tr('Save grid','Сохранить схему'),
        ok_callback=function()
            if not G_reader_settings then return end
            -- The user approved a specific CRPREF1 snapshot. The file might
            -- have been replaced since the review dialog opened; imported
            -- named presets already guard against this, but tap zones did
            -- not and could silently apply an older mapping.
            if filename and previewed_archive then
                local ok,reloaded=pcall(FS.read,dir(),filename)
                if not ok or not reloaded or
                   not same(reloaded,previewed_archive) then
                    return notify(tr('Archive changed since preview; tap grid not modified.',
                        'Архив изменился после просмотра. Схема касаний не изменена.'))
                end
            end
            local current_saved=G_reader_settings:readSetting('crossreader_zones_profile')
            local original=type(current_saved)=='table' and
                Profiles.copy(current_saved) or {}
            local target=Profiles.copy(original)
            target.short=Profiles.copy(zones.short)
            local stub=Capsule.make(nil,Named.empty(),{short=target.short})
            if not stub then return end
            local file=G_reader_settings.file
            if type(file)~='string' or file=='' then
                return notify(tr('Cannot verify global settings filename.',
                    'Не удалось подтвердить расположение глобальных настроек.'))
            end
            -- The nine-zone grid shares global LuaSettings with unrelated
            -- settings. An app session can update any of them between
            -- review and confirmation. Flushing a stale cached table
            -- would silently erase those newer changes.
            local disk_ok,disk_state=pcall(dofile,file)
            local cached=G_reader_settings.data
            if disk_ok then
                if type(disk_state)~='table' or type(cached)~='table'
                   or not same(disk_state,cached) then
                    return notify(tr(
                        'Reader settings were changed outside this editor. Reopen the book before importing tap zones; nothing was overwritten.',
                        'Настройки читалки изменены вне этого редактора. Переоткройте книгу перед импортом схемы касаний. Ничего не перезаписано.'))
                end
            elseif type(cached)~='table' or next(cached)~=nil then
                return notify(tr(
                    'Cannot verify current reader settings. Tap import cancelled.',
                    'Не удалось проверить текущие настройки. Импорт касаний отменён.'))
            end
            local saved=backup(owner)
            if not saved then
                return notify(tr('Settings backup failed; tap grid unchanged.',
                    'Не удалось сохранить резервную копию; схема не изменена.'))
            end
            G_reader_settings:saveSetting('crossreader_zones_profile',target)
            local flushed=pcall(G_reader_settings.flush,G_reader_settings)
            local opened,raw=pcall(dofile,file)
            if flushed and opened and type(raw)=='table' and
                same(raw.crossreader_zones_profile,target) then
                local rx=owner.readerx
                if rx and rx.zones and rx.zones.profile then
                    rx.zones.profile.short=Profiles.copy(target.short)
                    rx.zones:ensurePriority()
                    refresh(owner)
                    return notify(tr('Tap grid restored. Previous settings are in ',
                        'Схема восстановлена. Исходный архив: ')..saved)
                end
                return notify(tr(
                    'Tap grid saved; reopen the book to apply. Previous settings are in ',
                    'Схема сохранена. Переоткройте книгу. Исходный архив: ')..saved)
            end
            if current_saved==nil then
                G_reader_settings:delSetting('crossreader_zones_profile')
            else
                G_reader_settings:saveSetting('crossreader_zones_profile',current_saved)
            end
            pcall(G_reader_settings.flush,G_reader_settings)
            return notify(tr('Cannot verify tap grid save. Old mapping retained in memory.',
                'Сохранение схемы не подтверждено. Старая схема оставлена в памяти.'))
        end,
    })
end
function P.review(owner,filename)
    local ok,archive=pcall(FS.read,dir(),filename)
    if not ok or not archive then
        return notify(tr('Archive missing, corrupted or unsafe.',
                         'Архив отсутствует, повреждён или небезопасен.'))
    end
    local UIManager=require('ui/uimanager')
    local ButtonDialog=require('ui/widget/buttondialog')
    local dialog
    dialog=ButtonDialog:new{
        title=filename,
        buttons={{
            {text=tr('Import named style profiles…','Импортировать именованные профили…'),
             callback=function()
                UIManager:close(dialog)
                P.import_named(owner,filename,archive)
             end},
        },{
            {text=tr('Preview global style','Предпросмотр общего оформления'),
             callback=function()
                UIManager:close(dialog)
                P.preview_global(owner,archive.global_style)
             end},
        },{
            {text=tr('Restore 3×3 tap mapping…','Восстановить схему касаний 3×3…'),
             callback=function()
                UIManager:close(dialog)
                P.import_zones(owner,archive.tap_grid,filename,archive)
             end},
        }},
    }
    UIManager:show(dialog)
end
function P.listArchives()
    local ok,names=pcall(FS.list,dir())
    if ok and names then return names end
    return {}
end
function P.readArchive(filename)
    local ok,archive=pcall(FS.read,dir(),filename)
    if ok then return archive end
end
function P.choose(owner)
    local ok,names=pcall(FS.list,dir())
    if not ok or not names or #names==0 then
        return notify(tr('No private CRPREF1 archives in the settings folder.',
            'В папке настроек нет приватных архивов CRPREF1.'))
    end
    local UIManager=require('ui/uimanager')
    local ButtonDialog=require('ui/widget/buttondialog')
    local rows={}
    for _,name in ipairs(names) do
        local saved=name
        rows[#rows+1]={{text=saved,callback=function()
            if owner.capsule_dialog then UIManager:close(owner.capsule_dialog) end
            P.review(owner,saved)
        end}}
    end
    owner.capsule_dialog=ButtonDialog:new{
        title=tr('Private reading style archives','Резервные копии оформления'),
        buttons=rows,rows_per_page=6,
    }
    UIManager:show(owner.capsule_dialog)
end
return P
