-- Named style manager for the existing CrossReader visual editor.
-- Does not change the active global/book profile until Apply Preview is used.
local ROOT=assert(debug.getinfo(1,'S').source:match('^@(.+)/named_library_ui%.lua$'))
local Library=dofile(ROOT..'/named_library.lua')
local N={}
local function equal(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
    for k,v in pairs(b) do if a[k]==nil and v~=nil then return false end end
    return true
end
local function text(en,ru)
    local setting=G_reader_settings
    local lang=setting and setting:readSetting('language') or 'ru'
    return (lang or 'ru'):sub(1,2):lower()=='ru' and ru or en
end
local function alert(msg)
    local UIManager=require('ui/uimanager')
    local InfoMessage=require('ui/widget/infomessage')
    UIManager:show(InfoMessage:new{text=msg})
end
function N.init(owner)
    owner.named_library=Library
    owner.named_profiles,owner.named_library_error=Library.load(
        owner.store:readSetting('named_profiles'))
    return owner.named_profiles~=nil
end
function N.persist(owner,updated)
    if not owner.named_profiles or Library.validate(updated)~=true then
        return nil,'invalid current named library'
    end
    local old=owner.store:readSetting('named_profiles')
    local file=owner.store.file
    if type(file)~='string' or file=='' then
        return nil,'global styles file path missing'
    end
    -- Optimistic concurrency compares the entire file, not just the
    -- named profile key: a second reader may have changed global styles.
    -- Flushing a stale LuaSettings object could otherwise erase those edits.
    local readok,on_disk=pcall(dofile,file)
    if readok then
        if type(on_disk)~='table' or
           not equal(on_disk,owner.store.data) then
            return nil,'settings file was changed by another process'
        end
    elseif old~=nil or (type(owner.store.data)=='table' and
            next(owner.store.data)~=nil) then
        return nil,'original settings could not be verified on disk'
    end
    owner.store:saveSetting('named_profiles',owner.styles.copy(updated))
    local flushed=pcall(owner.store.flush,owner.store)
    local verified,data=pcall(dofile,file)
    if flushed and verified and type(data)=='table' and
       equal(data.named_profiles,updated) then
        owner.named_profiles=owner.styles.copy(updated)
        return true
    end
    if old==nil then owner.store:delSetting('named_profiles')
    else owner.store:saveSetting('named_profiles',old) end
    -- Retry rollback using upstream serializer, then verify; a low-level
    -- disk failure remains an explicit error, never reported as success.
    pcall(owner.store.flush,owner.store)
    return nil,'could not durably verify named style library'
end
function N.save(owner,name,profile,overwrite)
    if not owner.named_profiles then return nil,'named library unavailable' end
    local nextlib,reason=Library.save(
        owner.named_profiles,name,profile,overwrite==true)
    if not nextlib then return nil,reason end
    return N.persist(owner,nextlib)
end
function N.delete(owner,name)
    if not owner.named_profiles then return nil,'named library unavailable' end
    local nextlib,reason=Library.remove(owner.named_profiles,name)
    if not nextlib then return nil,reason end
    return N.persist(owner,nextlib)
end
function N.save_dialog(owner)
    if not owner.named_profiles then
        alert(text('Cannot write a damaged named profiles collection.',
                   'Библиотека именованных профилей повреждена. Запись запрещена.'))
        return
    end
    local UIManager=require('ui/uimanager')
    local MultiInputDialog=require('ui/widget/multiinputdialog')
    local dialog
    dialog=MultiInputDialog:new{
        title=text('Save a named style','Сохранить вариант оформления под именем'),
        fields={{
            hint=text('Profile name','Название профиля'),text='',
            description=text('Up to 48 Unicode characters',
                             'До 48 символов, включая кириллицу'),
        }},
        buttons={{
            {text=text('Cancel','Отмена'),id='close',
             callback=function()UIManager:close(dialog)end},
            {text=text('Save','Сохранить'),callback=function()
                local fields=dialog:getFields()
                local name=fields and fields[1]
                local ok=N.save(owner,name,owner.draft,false)
                if ok then UIManager:close(dialog) end
                alert(ok and text('Named profile saved and verified.',
                    'Именованный профиль сохранён и проверен на диске.')
                    or text('Invalid name, duplicate, full library or disk failure. Existing presets are unchanged.',
                       'Неверное имя, дубликат, заполненная библиотека или ошибка диска. Существующие профили сохранены.'))
            end},
        }},
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end
function N.available_fonts(profile)
    local requested={}
    for _,section in ipairs({'heading','subtitle','epigraph','author'}) do
        local font=profile[section] and profile[section].font
        if type(font)=='string' and font~='' then requested[font]=true end
    end
    if not next(requested) then return true end
    local okay,FontList=pcall(require,'fontlist')
    if not okay then return nil,'cannot query installed font list' end
    local scanned=pcall(FontList.getFontList,FontList)
    if not scanned then return nil,'font inventory could not be loaded' end
    local installed={}
    for _,entry in pairs(FontList.fontinfo or {}) do
        local item=type(entry)=='table' and entry[1]
        local font=item and item.name
        if type(font)=='string' then installed[font]=true end
    end
    for font in pairs(requested) do
        if not installed[font] then
            return nil,'named font is not installed on this device: '..font
        end
    end
    return true
end
function N.choose(owner,name)
    local original=owner.named_profiles and Library.find(owner.named_profiles,name)
    if not original then return end
    local UIManager=require('ui/uimanager')
    local ButtonDialog=require('ui/widget/buttondialog')
    local ConfirmBox=require('ui/widget/confirmbox')
    local dialog
    local function close()if dialog then UIManager:close(dialog)end end
    dialog=ButtonDialog:new{
        title=name,
        buttons={{
            {text=text('Apply preview','Применить для предпросмотра'),
             callback=function()
                close()
                local available=N.available_fonts(original)
                if not available then
                    return alert(text(
                        'This profile references a font not installed on this device. No silent font substitution was performed.',
                        'В профиле указан шрифт, отсутствующий на этом устройстве. Автоматическая подмена запрещена.'))
                end
                owner:_update(original)
                if owner.main_dialog then UIManager:close(owner.main_dialog) end
                owner:_show()
             end},
        },{
            {text=text('Overwrite with current draft','Перезаписать текущим оформлением'),
             callback=function()
                close()
                UIManager:show(ConfirmBox:new{
                    text=text('Overwrite this named profile?',
                              'Перезаписать именованный профиль?'),
                    ok_text=text('Overwrite','Перезаписать'),
                    ok_callback=function()
                        if not equal(owner.named_profiles and
                            Library.find(owner.named_profiles,name),original) then
                            return alert(text('Preset changed; retry.',
                                'Профиль изменился. Повторите выбор.'))
                        end
                        local ok=N.save(owner,name,owner.draft,true)
                        alert(ok and text('Named profile updated.',
                                         'Именованный профиль обновлён.')
                            or text('Could not verify saved profile.',
                                    'Сохранение профиля не подтверждено.'))
                    end,
                })
             end},
        },{
            {text=text('Delete named profile','Удалить именованный профиль'),
             callback=function()
                close()
                UIManager:show(ConfirmBox:new{
                    text=text('Delete the preset? Your current book style stays active.',
                              'Удалить профиль? Текущее оформление книги не изменится.'),
                    ok_text=text('Delete','Удалить'),
                    ok_callback=function()
                        if not equal(owner.named_profiles and
                            Library.find(owner.named_profiles,name),original) then
                            return alert(text('Preset changed; retry.',
                                'Профиль изменился. Повторите выбор.'))
                        end
                        local ok=N.delete(owner,name)
                        alert(ok and text('Named profile deleted.',
                                         'Именованный профиль удалён.')
                            or text('Profile removal could not be verified.',
                                    'Удаление профиля не подтверждено.'))
                    end,
                })
             end},
        }},
    }
    UIManager:show(dialog)
end
function N.show(owner)
    if not owner.named_profiles then
        return alert(text(
            'Named profile collection is damaged; do not reset automatically.',
            'Библиотека профилей повреждена. Автоматический сброс запрещён.'))
    end
    local names=Library.names(owner.named_profiles)
    if #names==0 then
        return alert(text('No named presets yet. Save your draft first.',
                          'Именованных профилей пока нет. Сохраните текущий вариант.'))
    end
    local ButtonDialog=require('ui/widget/buttondialog')
    local UIManager=require('ui/uimanager')
    local buttons={}
    for _,name in ipairs(names) do
        local selected=name
        buttons[#buttons+1]={{text=selected,callback=function()
            if owner.named_dialog then UIManager:close(owner.named_dialog) end
            N.choose(owner,selected)
        end}}
    end
    owner.named_dialog=ButtonDialog:new{
        title=text('Saved visual profiles','Именованные профили оформления'),
        buttons=buttons,rows_per_page=8,
    }
    UIManager:show(owner.named_dialog)
end
return N
