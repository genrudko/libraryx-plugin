-- CrossReader visual typography: semantic FB2/EPUB CSS controls.
-- Styles are managed separately from native KOReader tweaks and publisher CSS.
-- No page-count matching, hand-written CSS, networking, or external fonts.
local ButtonDialog=require('ui/widget/buttondialog')
local SpinWidget=require('ui/widget/spinwidget')
local UIManager=require('ui/uimanager')
local InfoMessage=require('ui/widget/infomessage')
local WidgetContainer=require('ui/widget/container/widgetcontainer')
local DataStorage=require('datastorage')
local LuaSettings=require('luasettings')
local Event=require('ui/event')
local logger=require('logger')
local Plugin=WidgetContainer:extend{name='readerxstyles',is_doc_only=true}
local SECTION_ORDER={'heading','subtitle','epigraph','author','paragraph'}
local LABELS={
    heading={'Chapter headings','Заголовки глав'},
    subtitle={'Subheadings','Подзаголовки'},
    epigraph={'Epigraphs','Эпиграфы'},
    author={'Epigraph authors','Авторы эпиграфов'},
    paragraph={'Body paragraphs','Основной текст'},
}
local PROPERTIES={
    heading={'page_start','size','font','align','bold','italic','before','after'},
    subtitle={'size','font','align','bold','italic','before','after'},
    epigraph={'size','font','align','bold','italic','left','right','before','after'},
    author={'size','font','align','bold','italic','before','after'},
    paragraph={'align','indent','gap'},
}
local FIELD_LABELS={
    size={'Size','Размер'},font={'Typeface','Шрифт'},
    align={'Alignment','Выравнивание'},
    bold={'Bold','Полужирный'},italic={'Italic','Курсив'},
    before={'Space above','Интервал сверху'},
    after={'Space below','Интервал снизу'},
    left={'Left indent','Отступ слева'},
    right={'Right indent','Отступ справа'},
    indent={'First-line indent','Красная строка'},
    gap={'Paragraph gap','Интервал между абзацами'},
    page_start={'Chapter page break','Начало главы'},
}
local ALIGN_TEXT={
    left={'Left','По левому краю'},center={'Center','По центру'},
    right={'Right','По правому краю'},justify={'Justified','По ширине'},
}
local PAGE_START_LABELS={
    inherit={'Use book / publisher setting','По правилам книги'},
    always={'Always start on a new page','Всегда с новой страницы'},
    auto={'Do not force a new page','Без принудительного разрыва'},
    grouped={'Keep consecutive headings together','Том, часть и первая глава вместе'},
}
local EPUB_MODE_LABELS={
    exact={'Explicit epigraph markers (safe)','Явная разметка эпиграфов (безопасно)'},
    common={'Common epigraph class names','Распространённые классы эпиграфа'},
    blockquotes={'Also ALL blockquotes (caution)','Также ВСЕ цитаты (осторожно!)'},
}
local function t(en,ru)
    local settings=G_reader_settings
    local lang=settings and settings:readSetting('language') or 'ru'
    return (lang or 'ru'):sub(1,2):lower()=='ru' and ru or en
end
local function label(item) return t(item[1],item[2]) end
local function valid_style(styles,p)
    return p and styles.validate(p)==true
end
-- Verify exactly what was written, not LuaSettings:flush's return value:
-- upstream flush() returns self even when util.writeToFile fails.
local function equal_data(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do
        if not equal_data(v,b[k]) then return false end
    end
    for k,v in pairs(b) do
        if a[k]==nil and v~=nil then return false end
    end
    return true
end
local function getformat(ui)
    local doc=ui and ui.document
    if not doc then return nil end
    -- KOReader's provisional is_fb2 may change during ReaderTypeset
    -- onReaderReady. File extension is authoritative for supported formats.
    local path=(doc.file or ''):lower()
    if path:match('%.epub$') then return 'epub' end
    if path:match('%.fb2$') or path:match('%.fb2%.zip$') then return 'fb2' end
    if doc.is_fb2 then return 'fb2' end
    if doc.is_epub then return 'epub' end
    return nil
end
function Plugin:init()
    self.styles=dofile(self.path..'/style_profiles.lua')
    self.store=LuaSettings:open(DataStorage:getSettingsDir()..'/crossreader-visual-styles.lua')
    self.named_ui=dofile(self.path..'/named_library_ui.lua')
    self.named_ui.init(self)
    local g=self.store:readSetting('global_profile')
    self.global_profile=valid_style(self.styles,g) and self.styles.copy(g) or nil
    local b=self.ui.doc_settings:readSetting('crossreader_book_style')
    self.book_profile=valid_style(self.styles,b) and self.styles.copy(b) or nil
    self.persisted=self.book_profile or self.global_profile
    self.draft=self.styles.copy(self.persisted or self.styles.DEFAULT)
    self.preview_active=false
    self.format=getformat(self.ui)
    logger.info('CrossReader visual styles loaded; global='..
        tostring(self.global_profile~=nil)..' book='..tostring(self.book_profile~=nil))
end
function Plugin:_install()
    if self.original_getter then return true end
    local st=self.ui and self.ui.styletweak
    if not st or type(st.getCssText)~='function'
       or not self.ui.typeset or not self.ui.document
       or not self.ui.document.setStyleSheet or not self.format then
        return false
    end
    self.original_raw_getter=rawget(st,"getCssText")
    self.original_getter=st.getCssText
    self.style_tweak=st
    local owner=self
    local wrapper=function(target)
        local original=owner.original_getter(target)
        local extra=owner.active_css
        if type(extra)~='string' or extra=='' then return original end
        return (owner.active_break_css or '')..'\n'..(original or '')..'\n'..extra
    end
    self.installed_getter=wrapper
    st.getCssText=wrapper
    return true
end
function Plugin:_set_live(profile)
    local css,break_css
    if profile then
        local reason
        css,reason=self.styles.css(profile,self.format,true)
        if not css then return false,reason end
        break_css=self.styles.breakCSS(profile,self.format)
    end
    if not self:_install() then return false,'CREEngine stylesheet unavailable' end
    local old,old_break=self.active_css,self.active_break_css
    local xp
    local doc=self.ui.document
    if type(doc.getXPointer)=='function' then
        local ok,current=pcall(doc.getXPointer,doc)
        if ok and type(current)=='string' and current~='' then xp=current end
    end
    self.active_css=css
    self.active_break_css=break_css
    -- ReaderTypeset will call the wrapped getCssText(), preserving
    -- original KOReader global and book-specific style tweaks.
    local ok,reason=pcall(function()
        self.ui:handleEvent(Event:new('ApplyStyleSheet'))
    end)
    if not ok then
        self.active_css=old
        self.active_break_css=old_break
        pcall(function()self.ui:handleEvent(Event:new('ApplyStyleSheet'))end)
        return false,'could not apply generated stylesheet'
    end
    if xp and type(doc.isXPointerInDocument)=='function'
       and doc:isXPointerInDocument(xp) then
        self.restore_serial=(self.restore_serial or 0)+1
        local serial=self.restore_serial
        UIManager:scheduleIn(0.3,function()
            if self.restore_serial~=serial or not self.ui or self.ui.document~=doc then return end
            if doc:isXPointerInDocument(xp) then
                pcall(function()self.ui:handleEvent(Event:new('GotoXPointer',xp))end)
            end
        end)
    end
    return true
end
function Plugin:onReaderReady()
    self.format=getformat(self.ui)
    if self.persisted and not self.format then
        logger.warn('CrossReader visual styles ignored: document not FB2/EPUB')
        return
    end
    if self.persisted and self.format then
        local ok=self:_set_live(self.persisted)
        if not ok then logger.warn('CrossReader persisted styles not applied') end
    end
end
function Plugin:_update(nextprofile)
    local ok,err=self:_set_live(nextprofile)
    if not ok then
        UIManager:show(InfoMessage:new{text=t('Style was not applied: ','Не удалось применить стиль: ')..tostring(err)})
        return false
    end
    self.draft=self.styles.copy(nextprofile)
    self.preview_active=true
    return true
end
function Plugin:_flush_book()
    local settings=self.ui and self.ui.doc_settings
    if not settings then return false end
    -- DocSettings:flush() returns its destination DIRECTORY, not the
    -- persisted bytes. Verify the exact sidecar after the write, as we
    -- already do for global LuaSettings; a truthy return is not proof that
    -- the per-book style survived a storage failure.
    local ok,location=pcall(settings.flush,settings)
    local filename=settings.sidecar_filename
    if ok and type(location)=='string' and location:sub(1,1)=='/'
       and type(filename)=='string' and filename~=''
       and not filename:find('/',1,true)
       and not filename:find(string.char(92),1,true)
       and filename~='.' and filename~='..' then
        local verified,on_disk=pcall(dofile,location..'/'..filename)
        if verified and type(on_disk)=='table'
           and equal_data(on_disk.crossreader_book_style,
                          settings:readSetting('crossreader_book_style')) then
            return true
        end
    end
    UIManager:show(InfoMessage:new{text=t(
        'Book style was not verified on disk. Previous settings were restored in memory; check storage before closing the book.',
        'Сохранение оформления книги на диск не подтверждено. Прежние настройки восстановлены в памяти; проверьте накопитель до закрытия книги.')})
    return false
end
-- Returns true only after the actual global file can be reread and
-- contains the expected full profile. No false success on read-only media.
function Plugin:_persist_global(profile)
    -- Global and named presets live in the same LuaSettings file. A second
    -- app session may have saved a named preset after this plugin loaded.
    -- LuaSettings:flush serializes the WHOLE cached table; without checking
    -- it would silently replace other sessions' changes.
    local file=self.store.file
    if type(file)~='string' or file=='' then
        UIManager:show(InfoMessage:new{text=t(
            'Global styles storage path is unavailable. Nothing was changed.',
            'Не найден файл общего оформления. Изменения не сохранены.')})
        return false
    end
    local readable,on_disk=pcall(dofile,file)
    if readable then
        if type(on_disk)~='table' or
           not equal_data(on_disk,self.store.data) then
            UIManager:show(InfoMessage:new{text=t(
                'Styles settings changed outside this editor. Your preview was kept, but nothing was overwritten. Reopen the book to load the latest settings.',
                'Настройки оформления изменены вне редактора. Предпросмотр сохранён, но ничего не перезаписано. Переоткройте книгу для загрузки новых настроек.')})
            return false
        end
    elseif type(self.store.data)~='table' or
           next(self.store.data)~=nil then
        UIManager:show(InfoMessage:new{text=t(
            'Cannot verify the existing styles file. Save cancelled to protect presets.',
            'Не удалось проверить файл оформления. Сохранение отменено для защиты профилей.')})
        return false
    end
    local old=self.store:readSetting('global_profile')
    if profile==nil then
        self.store:delSetting('global_profile')
    else
        self.store:saveSetting('global_profile',self.styles.copy(profile))
    end
    local called=pcall(self.store.flush,self.store)
    local readable,stored=false,nil
    if called and type(self.store.file)=='string' and self.store.file~='' then
        local ok,data=pcall(dofile,self.store.file)
        readable=ok and type(data)=='table'
        if readable then stored=data.global_profile end
    end
    if readable and equal_data(stored,profile) then return true end
    if old==nil then
        self.store:delSetting('global_profile')
    else
        self.store:saveSetting('global_profile',old)
    end
    UIManager:show(InfoMessage:new{text=t(
        'Could not verify the saved global profile. Previous profile remains in memory; check storage before exiting.',
        'Сохранение общего профиля НЕ подтверждено. Прежний профиль оставлен в памяти; проверьте накопитель до выхода.')})
    return false
end
function Plugin:_commit(scope)
    local proposed=self.styles.copy(self.draft)
    if scope=='global' then
        local previous_global=self.store:readSetting('global_profile')
        if not self:_persist_global(proposed) then return false end
        -- The book override would otherwise mask the new global profile.
        -- Two KOReader setting files cannot be committed atomically; if the
        -- second file fails, attempt rollback of the already-written first.
        local previous_book=self.ui.doc_settings:readSetting('crossreader_book_style')
        if previous_book~=nil then
            self.ui.doc_settings:delSetting('crossreader_book_style')
            if not self:_flush_book() then
                self.ui.doc_settings:saveSetting('crossreader_book_style',previous_book)
                self:_persist_global(previous_global)
                return false
            end
        end
        self.global_profile=self.styles.copy(proposed)
        self.book_profile=nil
    else
        local previous=self.ui.doc_settings:readSetting('crossreader_book_style')
        self.ui.doc_settings:saveSetting('crossreader_book_style',proposed)
        if not self:_flush_book() then
            if previous==nil then
                self.ui.doc_settings:delSetting('crossreader_book_style')
            else
                self.ui.doc_settings:saveSetting('crossreader_book_style',previous)
            end
            return false
        end
        self.book_profile=self.styles.copy(proposed)
    end
    self.persisted=self.styles.copy(proposed)
    self.preview_active=false
    logger.info('CrossReader styles saved scope='..scope)
    return true
end
function Plugin:_revert()
    if not self.format then return end
    if self:_set_live(self.persisted) then
        self.draft=self.styles.copy(self.persisted or self.styles.DEFAULT)
        self.preview_active=false
    end
end
function Plugin:_reset_book()
    local previous=self.ui.doc_settings:readSetting('crossreader_book_style')
    if previous~=nil then
        self.ui.doc_settings:delSetting('crossreader_book_style')
        if not self:_flush_book() then
            self.ui.doc_settings:saveSetting('crossreader_book_style',previous)
            return false
        end
    end
    self.book_profile=nil
    self.persisted=self.global_profile
    self:_revert()
    return true
end
function Plugin:_clear_global_and_book()
    local previous=self.store:readSetting('global_profile')
    if not self:_persist_global(nil) then return false end
    if not self:_reset_book() then
        self:_persist_global(previous) -- best-effort rollback
        return false
    end
    self.global_profile=nil
    self.persisted=nil
    self:_revert()
    return true
end
function Plugin:settingsFontNames(section)
    local FontList=require('fontlist')
    local initialized,problem=pcall(FontList.getFontList,FontList)
    if not initialized then return nil,problem end
    local names,found={},{}
    for _,info in pairs(FontList.fontinfo or {}) do
        local entry=type(info)=='table' and info[1]
        local name=entry and entry.name
        if type(name)=='string' and not found[name] and self.styles.set(self.draft,section,'font',name) then
            names[#names+1]=name;found[name]=true
        end
    end
    table.sort(names)
    return names
end
function Plugin:settingsSections()
    local items={}
    for _,section in ipairs(SECTION_ORDER) do items[#items+1]={key=section,label=label(LABELS[section])} end
    return items
end
function Plugin:settingsFields(section)
    local items={}
    for _,field in ipairs(PROPERTIES[section]) do
        local spec=self.styles.SPECS[section][field]
        local item={key=field,label=label(FIELD_LABELS[field]),spec=spec,value=self.draft[section][field],display=self:_value(section,field)}
        if field=='page_start' then
            item.choices={}
            for _,v in ipairs({'inherit','grouped','always','auto'}) do item.choices[#item.choices+1]={key=v,label=label(PAGE_START_LABELS[v])} end
            item.value=item.value or 'inherit'
        elseif spec[1]=='enum' then
            item.choices={}
            for _,v in ipairs(spec[2]) do item.choices[#item.choices+1]={key=v,label=label(ALIGN_TEXT[v])} end
        end
        items[#items+1]=item
    end
    if section=='epigraph' and self.format=='epub' then
        local value=self.styles.epubMode(self.draft)
        local item={key='epub_mode',label=t('EPUB epigraph markup','Разметка эпиграфов EPUB'),
            spec={'enum'},value=value,display=label(EPUB_MODE_LABELS[value]),choices={}}
        for _,v in ipairs(self.styles.EPUB_EPIGRAPH_ORDER) do item.choices[#item.choices+1]={key=v,label=label(EPUB_MODE_LABELS[v])} end
        items[#items+1]=item
    end
    return items
end
function Plugin:settingsApply(section,field,value)
    local new
    if field=='epub_mode' then new=self.styles.setEpubMode(self.draft,value)
    else new=self.styles.set(self.draft,section,field,value) end
    if new then return self:_update(new) end
    return false
end
function Plugin:_choose_font(section)
    local names,problem=self:settingsFontNames(section)
    if not names then
        logger.warn('CrossReader font inventory unavailable: '..tostring(problem))
        UIManager:show(InfoMessage:new{text=t('Could not scan installed fonts.','Не удалось прочитать список установленных шрифтов.')})
        return
    end
    local buttons={}
    local function add(value,title)
        buttons[#buttons+1]={{text=title,callback=function()
            local new=self.styles.set(self.draft,section,'font',value)
            if new then self:_update(new) end
            if self.font_dialog then UIManager:close(self.font_dialog);self.font_dialog=nil end
            self:_edit_section(section)
        end}}
    end
    add('',t('Inherited from book','Наследовать шрифт книги'))
    for _,name in ipairs(names) do add(name,name) end
    -- Even when a custom font has vanished from the device, the user must
    -- be able to remove that stale override and inherit the book font.
    -- Returning early here previously trapped the section on a missing face.
    self.font_dialog=ButtonDialog:new{
        title=#names==0 and t('No installed fonts; inherit from book',
                              'Нет доступных шрифтов — наследовать шрифт книги')
                           or t('Choose an installed font','Выбрать установленный шрифт'),
        buttons=buttons,rows_per_page=7,
    }
    UIManager:show(self.font_dialog)
end
function Plugin:_pick_number(section,field,spec)
    local old=self.draft[section][field]
    local decimals=spec[4]~=math.floor(spec[4])
    local unit=(field=='size' or field=='left' or field=='right') and '%' or 'em'
    UIManager:show(SpinWidget:new{
        title_text=label(FIELD_LABELS[field]),
        value=old,value_min=spec[2],value_max=spec[3],
        value_step=spec[4],value_hold_step=spec[4]*5,
        precision=decimals and '%.1f' or '%d',
        unit=unit,wrap=false,
        callback=function(widget)
            local n=decimals and math.floor(widget.value*10+0.5)/10 or widget.value
            local new=self.styles.set(self.draft,section,field,n)
            if new then self:_update(new) end
            self:_edit_section(section)
        end,
        cancel_callback=function()self:_edit_section(section)end,
    })
end
function Plugin:_pick_align(section,spec)
    local buttons={}
    for _,value in ipairs(spec[2]) do
        buttons[#buttons+1]={{text=label(ALIGN_TEXT[value]),callback=function()
            local new=self.styles.set(self.draft,section,'align',value)
            if new then self:_update(new) end
            if self.align_dialog then
                UIManager:close(self.align_dialog);self.align_dialog=nil
            end
            self:_edit_section(section)
        end}}
    end
    self.align_dialog=ButtonDialog:new{
        title=label(FIELD_LABELS.align),buttons=buttons}
    UIManager:show(self.align_dialog)
end
function Plugin:_pick_page_start()
    local buttons={}
    for _,mode in ipairs({'inherit','grouped','always','auto'}) do
        buttons[#buttons+1]={{text=label(PAGE_START_LABELS[mode])..
             ((self.draft.heading.page_start or 'inherit')==mode and ' ✓' or ''),
             callback=function()
                 local next=self.styles.set(self.draft,'heading','page_start',mode)
                 if next then self:_update(next) end
                 if self.page_start_dialog then
                     UIManager:close(self.page_start_dialog)
                     self.page_start_dialog=nil
                 end
                 self:_edit_section('heading')
             end}}
    end
    self.page_start_dialog=ButtonDialog:new{
        title=t('Chapter start position','Начало главы'),
        buttons=buttons,rows_per_page=4,
    }
    UIManager:show(self.page_start_dialog)
end
function Plugin:_edit_control(section,field)
    if section=='heading' and field=='page_start' then
        return self:_pick_page_start()
    end
    local spec=self.styles.SPECS[section][field]
    if spec[1]=='font' then return self:_choose_font(section) end
    if spec[1]=='number' then return self:_pick_number(section,field,spec) end
    if spec[1]=='enum' then return self:_pick_align(section,spec) end
    if spec[1]=='bool' then
        local next=self.styles.set(self.draft,section,field,not self.draft[section][field])
        if next then self:_update(next) end
        self:_edit_section(section)
    end
end
function Plugin:_value(section,field)
    local v=self.draft[section][field]
    if section=='heading' and field=='page_start' then
        return label(PAGE_START_LABELS[v or 'inherit'])
    end
    if type(v)=='boolean' then return v and '✓' or '—' end
    if field=='font' then return v=='' and t('inherit','как в книге') or v end
    if field=='align' then return label(ALIGN_TEXT[v]) end
    if field=='size' or field=='left' or field=='right' then return tostring(v)..'%' end
    return tostring(v)..' em'
end
function Plugin:_pick_epub_mode()
    if self.format~='epub' then return end
    local rows={}
    for _,mode in ipairs(self.styles.EPUB_EPIGRAPH_ORDER) do
        rows[#rows+1]={{text=label(EPUB_MODE_LABELS[mode])..
            (self.styles.epubMode(self.draft)==mode and ' ✓' or ''),
            callback=function()
                local candidate=self.styles.setEpubMode(self.draft,mode)
                if candidate then self:_update(candidate) end
                if self.epub_mode_dialog then
                    UIManager:close(self.epub_mode_dialog)
                    self.epub_mode_dialog=nil
                end
                self:_edit_section('epigraph')
            end}}
    end
    self.epub_mode_dialog=ButtonDialog:new{
        title=t('EPUB: which blocks are epigraphs?',
                'EPUB: какие блоки считать эпиграфами?'),
        buttons=rows,rows_per_page=5,
    }
    UIManager:show(self.epub_mode_dialog)
end
function Plugin:_edit_section(section)
    if not self.format then
        UIManager:show(InfoMessage:new{text=t('Only FB2 and EPUB are supported.','Поддерживаются только FB2 и EPUB.')})
        return
    end
    local rows={}
    for _,field in ipairs(PROPERTIES[section]) do
        rows[#rows+1]={{text=label(FIELD_LABELS[field])..': '..self:_value(section,field),
            callback=function()
                if self.section_dialog then UIManager:close(self.section_dialog);self.section_dialog=nil end
                self:_edit_control(section,field)
            end}}
    end
    if section=='epigraph' and self.format=='epub' then
        rows[#rows+1]={{text=t('EPUB epigraph markup','Разметка эпиграфов EPUB')..
            ': '..label(EPUB_MODE_LABELS[self.styles.epubMode(self.draft)]),
            callback=function()
                if self.section_dialog then
                    UIManager:close(self.section_dialog)
                    self.section_dialog=nil
                end
                self:_pick_epub_mode()
            end}}
    end
    rows[#rows+1]={{text=t('Back to styles','Назад к стилям'),
        callback=function()
            if self.section_dialog then UIManager:close(self.section_dialog);self.section_dialog=nil end
            self:_show()
        end}}
    self.section_dialog=ButtonDialog:new{
        title=label(LABELS[section])..(self.preview_active and ' *' or ''),
        rows_per_page=7,buttons=rows,
    }
    UIManager:show(self.section_dialog)
end
function Plugin:_show()
    if not self.format then
        UIManager:show(InfoMessage:new{text=t('Styles currently support FB2/EPUB only.','Редактор поддерживает FB2/EPUB.')})
        return
    end
    local rows={}
    for _,section in ipairs(SECTION_ORDER) do
        rows[#rows+1]={{text=label(LABELS[section]),callback=function()
            if self.main_dialog then UIManager:close(self.main_dialog);self.main_dialog=nil end
            self:_edit_section(section)
        end}}
    end
    rows[#rows+1]={
        {text=t('Classic preset','Классический профиль'),callback=function()
            self:_update(self.styles.copy(self.styles.PRESETS.classic))
            if self.main_dialog then UIManager:close(self.main_dialog) end
            self:_show()
        end},
        {text=t('Compact preset','Компактный профиль'),callback=function()
            self:_update(self.styles.copy(self.styles.PRESETS.compact))
            if self.main_dialog then UIManager:close(self.main_dialog) end
            self:_show()
        end},
    }
    rows[#rows+1]={
        {text=t('Save named preset','Сохранить под именем'),callback=function()
            self.named_ui.save_dialog(self)
        end},
        {text=t('Browse named presets','Именованные профили'),callback=function()
            self.named_ui.show(self)
        end},
    }
    rows[#rows+1]={
        {text=t('Export settings archive','Создать архив оформления'),callback=function()
            dofile(self.path..'/portable_ui.lua').export(self)
        end},
        {text=t('Import settings archive','Восстановить оформление из архива'),callback=function()
            dofile(self.path..'/portable_ui.lua').choose(self)
        end},
    }
    rows[#rows+1]={
        {text=t('Save for this book','Сохранить для книги'),callback=function()
            self:_commit('book')
            if self.main_dialog then UIManager:close(self.main_dialog) end
            self:_show()
        end},
        {text=t('Save as global default','Сохранить для всех книг'),callback=function()
            self:_commit('global')
            if self.main_dialog then UIManager:close(self.main_dialog) end
            self:_show()
        end},
    }
    rows[#rows+1]={
        {text=t('Discard preview','Отменить изменения'),callback=function()
            self:_revert()
            if self.main_dialog then UIManager:close(self.main_dialog) end
            self:_show()
        end},
        {text=t('Use global for book','Сбросить настройки книги'),callback=function()
            self:_reset_book()
            if self.main_dialog then UIManager:close(self.main_dialog) end
            self:_show()
        end},
    }
    rows[#rows+1]={{text=t('Clear global default and this book','Сбросить общий профиль и эту книгу'),
        callback=function()
            self:_clear_global_and_book()
            if self.main_dialog then UIManager:close(self.main_dialog) end
            self:_show()
        end}}
    self.main_dialog=ButtonDialog:new{
        title=t('ReaderX: visual styles','ReaderX: оформление')..
              (self.preview_active and t(' (unsaved preview)',' (предпросмотр)') or ''),
        buttons=rows,rows_per_page=7,
    }
    UIManager:show(self.main_dialog)
end
-- An explicit entry point for other locally installed CrossReader reader
-- controls. ReaderMenu.menu_items can be built lazily, so callers should
-- use the registered ReaderUI module rather than probing the menu cache.
function Plugin:openEditor()
    if self.readerx and self.readerx.openSettings then return self.readerx:openSettings("text") end
    return self:_show()
end
function Plugin:onCloseDocument()
    self.restore_serial=(self.restore_serial or 0)+1
    if self.style_tweak and self.original_getter
       and self.style_tweak.getCssText==self.installed_getter then
        self.style_tweak.getCssText=self.original_raw_getter
    end
    self.style_tweak=nil
    self.original_getter=nil
    self.original_raw_getter=nil
    self.installed_getter=nil
    self.active_css=nil
    self.active_break_css=nil
end
return Plugin
