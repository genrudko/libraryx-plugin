-- Unified ReaderX settings routes. UI owns navigation, domain modules own data.
local UI=require("ui/uimanager")
local Device=require("device")
local Event=require("ui/event")
local Spin=require("ui/widget/spinwidget")
local Info=require("ui/widget/infomessage")
local Confirm=require("ui/widget/confirmbox")
local View=require("readerxsettingsview")
local Sync=require("readerxsync")
local Typography=require("readerxtypography")
local Help=require("readerxhelp")
local C={}
C.__index=C
local function equal(a,b)
 if type(a)~=type(b) then return false end
 if type(a)~="table" then return a==b end
 for k,v in pairs(a) do if not equal(v,b[k]) then return false end end
 for k,v in pairs(b) do if a[k]==nil and v~=nil then return false end end
 return true
end
local function save(k,v) G_reader_settings:saveSetting("readerx_"..k,v);G_reader_settings:flush() end
local function fmt(n)
 if type(n)~="number" then return tostring(n or "") end
 if n==math.floor(n) then return tostring(n) end
 return string.format("%.1f",n)
end
function C.new(owner) return setmetatable({owner=owner},C) end
function C:t(ru,en)
 return tostring(G_reader_settings:readSetting("language","en")):lower():sub(1,2)=="ru" and ru or en
end
function C:open(route)
 if self.view and not self.view.closed then
  if route and self.view:frame().route~=route then self.view:push(route) end
  return true
 end
 local r=self.owner
 if r.closed then return false end
 if not self.library_only and r.ui.menu and r.ui.menu.menu_container then r.ui.menu:onCloseReaderMenu() end
 local initial=self.library_only and "library_settings" or "root"
 self.view=View:new{controller=self,initial=initial}
 if route and route~=initial then self.view:push(route) end
 UI:show(self.view)
 return true
end
-- Also used by bundled LibraryX when no book is open. The standalone
-- upstream plugin retains its own settings if ReaderX is not installed.
function C.openLibrary(lx,route)
 route=route or "library_settings"
 if not lx or not lx.ui then return false end
 local r=lx.ui.readerx
 if r and r.openSettings and not r.closed then return r:openSettings(route) end
 local c=lx.readerx_library_settings
 if not c then
  local path=lx.path:gsub("/+$",""):gsub("libraryx%.koplugin$","readerx.koplugin")
  c=C.new{ui=lx.ui,path=path,libraryx=lx};c.library_only=true
  lx.readerx_library_settings=c
 end
 return c:open(route)
end
function C:openHelp(v)
 local frame=v:frame()
 if frame.route=="help_hub" then return end
 if frame.route=="help_topic" then v:push("help_hub");return end
 local route=frame.route
 if route=="choice" and #v.stack>1 then route=v.stack[#v.stack-1].route end
 if route=="root" or route=="about" then v:push("help_hub") else v:push("help_topic",{topic=Help.forRoute(route)}) end
end
function C:rowHelp(row)
 local msg=row.label..(row.value~=nil and "\n"..tostring(row.value) or "")
 if row.desc then msg=msg.."\n\n"..row.desc end
 local hint=Help.hint(row.id,function(a,b)return self:t(a,b)end)
 if hint and hint~=row.desc then msg=msg.."\n\n"..hint end
 if not row.desc and not hint then msg=msg.."\n\n"..self:t("Справка раздела — кнопка ? вверху.","Section help: tap ? in the header.") end
 self:info(msg)
end
function C:refreshSync()
 if not self.view or self.view.closed or self.view.preview then return end
 local route=self.view:frame().route
 if route=="sync" or route=="sync_status" or route=="deluxe" then self.view:refresh() end
end
function C:refresh()
 if self.view and not self.view.closed then self.view:refresh() end
end
function C:info(msg) UI:show(Info:new{text=msg}) end
function C:confirm(msg,fn,ok)
 UI:show(Confirm:new{text=msg,ok_text=ok or self:t("Подтвердить","Confirm"),
  cancel_text=self:t("Отмена","Cancel"),ok_callback=function() fn();self:refresh() end})
end
function C:forceClose()
 if self.view and not self.view.closed then UI:close(self.view) end
end
function C:close(v)
 local s=self.owner.styles
 if self:styleReady() and s.preview_active then
  if v:frame().route~="close_draft" then v:push("close_draft") end
 else self:forceClose() end
end
function C:number(label,value,lo,hi,step,unit,apply,desc)
 local decimals=step<1
 if type(value)~="number" or value~=value then value=lo end
 value=math.max(lo,math.min(hi,value))
 UI:show(Spin:new{title_text=label,value=value,value_min=lo,value_max=hi,value_step=step,
  value_hold_step=step*5,precision=decimals and "%.1f" or "%d",unit=unit,wrap=false,
  ok_always_enabled=true,info_text=desc,ok_text=self:t("Применить","Apply"),
  cancel_text=self:t("Отмена","Cancel"),callback=function(w)
   local val=decimals and math.floor(w.value*10+.5)/10 or w.value
   apply(val);self:refresh()
  end})
end
function C:choice(v,title,choices,current,apply)
 v:push("choice",{title=title,choices=choices,current=current,apply=apply})
end
function C:integratedStyles()
 local s=self.owner.styles
 return s and s.settingsFields~=nil and s.settingsSections~=nil and s.named_ui~=nil
end
function C:styleReady()
 local s=self.owner.styles
 return self:integratedStyles() and s.format~=nil
end
function C:styleStatus()
 local s=self.owner.styles
 if not s then return self:t("Недоступно","Unavailable") end
 if s.preview_active then return self:t("Не сохранено","Unsaved") end
 if s.book_profile then return self:t("Для книги","This book") end
 if s.global_profile then return self:t("Общий профиль","Global profile") end
 return self:t("По умолчанию","Default")
end
function C:quickCategories(z)
 local groups={
  {key="nav",label=self:t("Навигация по книге","Reading navigation"),actions={"previous_page","next_page","previous_chapter","next_chapter","first_page","last_page","go_to_page","skim","history_back","history_forward","table_of_contents","book_map"}},
  {key="book",label=self:t("Библиотека и закладки","Library and bookmarks"),actions={"library","recent_books","bookmarks","bookmark_toggle","bookmark_previous","bookmark_next","book_status","book_info","book_description","text_search","dictionary"}},
  {key="screen",label=self:t("Экран и оформление","Screen and appearance"),actions={"rotate_left","rotate_right","rotate_180","orientation","night_mode","frontlight","light_toggle","full_refresh","font_bigger","font_smaller","visual_styles"}},
  {key="sync",label=self:t("Синхронизация и сеть","Sync and network"),actions={"deluxe_push","deluxe_pull","deluxe_auto","energy_sync_progress","energy_sync_pull","wifi_toggle","sync_settings","backup_settings"}},
  {key="menu",label=self:t("Меню и настройки","Menus and settings"),actions={"main_menu","reading_settings","readerx_settings","edit_panel"}},
  {key="extensions",label=self:t("Режимы и дополнительные действия","Modes and extra actions"),actions={"reading_modes","current_series","native_slot_1","native_slot_2","native_slot_3","native_slot_4","macro_1","macro_2","macro_3","macro_4"}},
 }
 local seen={}
 for _,g in ipairs(groups) do for _,a in ipairs(g.actions) do seen[a]=true end end
 local other={}
 for _,a in ipairs(z.quick_model.actions) do if not seen[a] then other[#other+1]=a end end
 if #other>0 then groups[#groups+1]={key="other",label=self:t("Другие действия","Other actions"),actions=other} end
 return groups
end
function C:zoneCategories(z)
 local groups=self:quickCategories(z)
 local by={}
 for _,g in ipairs(groups) do for _,a in ipairs(g.actions) do by[a]=g.key end end
 local out,lookup={},{}
 for _,g in ipairs(groups) do local r={key=g.key,label=g.label,actions={}};lookup[g.key]=r;out[#out+1]=r end
 local other={key="zone_other",label=self:t("Другие действия","Other actions"),actions={}}
 for _,a in ipairs(z:settingsActions()) do
  if a.id~=0 then
   local dest=lookup[by[z.zones.COMMAND[a.id]]] or other
   dest.actions[#dest.actions+1]=a.id
  end
 end
 if #other.actions>0 then out[#out+1]=other end
 local filtered={}
 for _,g in ipairs(out) do if #g.actions>0 then filtered[#filtered+1]=g end end
 return filtered
end
function C:previewPanel(v)
 local z=self.owner.zones
 local Panel=dofile(z.path.."/quick_panel.lua")
 v:enterPreview()
 local panel
 panel=Panel:new{model=z.quick_model,config=z.quick_menu,path=z.path,
  label=function(a) return z:settingsQuickLabel(a) end,available=function(a) return z:_quickAvailable(a) end,
  dispatch=function() end}
 -- Non-destructive preview: no actual book action or network call.
 local close=panel.onCloseWidget
 panel.onCloseWidget=function(w) close(w);if not v.closed then v:leavePreview() end end
 UI:show(panel)
end
function C:testZones(v)
 local z=self.owner.zones
 local Preview=dofile(z.path.."/zone_preview.lua")
 local g=self.owner.active and self.owner:geometry()
 local p=Preview:new{model=z.zones,sizes=z.sizes,header=0,footer=g and g.footer_content or 0,
  bottom_edge=g and g.bottom_edge or 0,test=true,hint=self:t("Тап — проверка. Удержание — назад.","Tap to test. Hold to return."),
  blocked=self:t("Панель ReaderX","ReaderX bar"),label=function(i) return z:_shortActionName(z.profile.short[i]) end,
  action_name=function(i) return z:_actionName(z.profile.short[i]) end,
  back=function() if not v.closed then v:refresh() end end}
 UI:show(p)
end
function C:saveNamed(v)
 local s=self.owner.styles
 local d
 d=require("ui/widget/inputdialog"):new{title=self:t("Название профиля","Profile name"),input="",
  input_hint=self:t("До 48 символов","Up to 48 characters"),allow_newline=false,
  buttons={{{text=self:t("Отмена","Cancel"),id="close",callback=function() UI:close(d) end},
   {text=self:t("Сохранить","Save"),is_enter_default=true,callback=function()
    local name=d:getInputText()
    local ok=s.named_ui.save(s,name,s.draft,false)
    if ok then UI:close(d);v:refresh()
    else self:info(self:t("Не удалось сохранить: проверь название, дубликаты и накопитель.","Could not save. Check name, duplicates and storage.")) end
   end}}}}
 UI:show(d);d:onShowKeyboard()
end
function C:page(frame,v)
 local r=self.owner;local z=r.zones;local s=r.styles;local a=frame.args
 local route=frame.route;local rows={};local title
 local function t(ru,en) return self:t(ru,en) end
 local function row(id,label,opts) opts=opts or {};opts.id=id;opts.label=label;rows[#rows+1]=opts end
 local function section(label) rows[#rows+1]={kind="section",label=label} end
 local function note(id,label,desc) row(id,label,{desc=desc,enabled=false}) end
 local function nav(id,label,dest,args,desc,enabled,value,icon)
  row(id,label,{arrow=true,desc=desc,enabled=enabled,value=value,icon=icon,action=function() v:push(dest,args) end})
 end
 local function action(id,label,fn,desc,enabled)
  row(id,label,{desc=desc,enabled=enabled,action=fn})
 end
 local function toggle(id,label,value,fn,desc,enabled)
  row(id,label,{toggle=value==true,desc=desc,enabled=enabled,action=function() fn(not value);v:refresh() end})
 end
 local function number(id,label,value,lo,hi,step,unit,fn,desc,display)
  row(id,label,{value=display or fmt(value)..(unit or ""),arrow=true,desc=desc,
   action=function() self:number(label,value,lo,hi,step,unit,fn,desc) end})
 end
 local function choice(id,label,value,choices,fn,desc,enabled)
  local display
  for _,c in ipairs(choices) do if c.key==value then display=c.label end end
  row(id,label,{arrow=true,desc=desc or display,enabled=enabled,
   action=function() self:choice(v,label,choices,value,fn) end})
 end
 local function draftActions()
  section(t("ПРИМЕНЕНИЕ ОФОРМЛЕНИЯ","APPLY STYLES"))
  note("draft_status",self:styleStatus(),s.preview_active and t("Изменения видны в книге, но ещё не сохранены.","Changes are visible in the book but not saved.") or nil)
  action("style_preview",t("Посмотреть страницу","Preview page"),function() v:enterPreview() end)
  action("style_book",t("Сохранить для этой книги","Save for this book"),function() s:_commit("book");v:refresh() end)
  action("style_global",t("Сохранить для всех книг","Save for all books"),function()
   self:confirm(t("Сделать текущее оформление общим? Особый профиль этой книги будет снят.","Make the current style global? This book override will be cleared."),function() s:_commit("global") end,t("Сохранить","Save"))
  end)
  action("style_revert",t("Отменить несохранённые изменения","Discard unsaved changes"),function() s:_revert();v:refresh() end,nil,s.preview_active)
 end
 if route=="root" then
  title=t("Настройки ReaderX","ReaderX settings")
  nav("text",t("Оформление текста","Text appearance"),"text",nil,t("Шрифт, поля, интервалы, стили глав","Font, margins, spacing, chapter styles"),nil,nil,"settings_text")
  nav("layout",t("Интерфейс чтения","Reading interface"),"layout",nil,t("Колонтитулы, шкала и индикаторы","Header, footer, progress and indicators"),nil,nil,"settings_layout")
  nav("reading_modes",t("Режимы чтения","Reading modes"),"reading_modes",nil,t("Комплексные профили и быстрые пресеты","Whole-reading profiles and presets"),nil,nil,"settings_profiles")
  if r.ui.libraryx then nav("libraryx",t("Библиотека LibraryX","LibraryX library"),"libraryx",nil,t("Умные полки, серии, OPDS, каталог","Smart shelves, series, OPDS and catalog"),nil,nil,"library") end
  nav("sync",t("Синхронизация и Wi-Fi","Sync and Wi-Fi"),"sync",nil,t("Состояние, серверы, автоматический обмен","Status, servers and automatic exchange"),nil,nil,"settings_sync")
  nav("zones",t("Зоны касания","Tap zones"),"zones",nil,t("Назначения, размеры, проверка","Assignments, sizes, test"),z~=nil,nil,"settings_zones")
  nav("quick",t("Быстрая панель и действия","Quick panel and actions"),"quick",nil,t("Кнопки, ряды, цепочки действий","Buttons, rows and sequences"),z~=nil,nil,"settings_quick")
  if self:integratedStyles() then nav("profiles",t("Профили оформления","Style profiles"),"profiles",nil,t("Стили текста, сохранение и перенос","Text styles, saving and transfer"),nil,nil,"settings_profiles") end
  nav("maintenance",t("Обслуживание","Maintenance"),"maintenance",nil,t("Обновления, бэкапы, диагностика","Updates, backups, diagnostics"),nil,nil,"settings_profiles")
  nav("help_hub",t("Справка и о программе","Help and about"),"help_hub",nil,t("Руководство по всем функциям","Guide to all features"),nil,nil,"book_info")
 elseif route=="help_hub" then
  title=t("Справка ReaderX","ReaderX help")
  for _,topic in ipairs(Help.topics) do
   if not self.library_only or topic[1]=="start" or topic[1]=="library" or topic[1]=="shelves" or topic[1]=="series" or topic[1]=="network" or topic[1]=="cloud" then
    nav("help_"..topic[1],t(topic[2],topic[3]),"help_topic",{topic=topic[1]})
   end
  end
  nav("about",t("О ReaderX Suite","About ReaderX Suite"),"about")
 elseif route=="help_topic" or route=="library_shelves_help" then
  local topic=Help.topic(route=="library_shelves_help" and "shelves" or a.topic)
  title=t(topic[2],topic[3])
  for i,b in ipairs(topic[4]) do row("help_text_"..i,t(b[1],b[2]),{kind="help",desc=t(b[3],b[4])}) end
  nav("help_contents",t("Содержание справки","Help contents"),"help_hub")
 elseif route=="libraryx" and r.ui.libraryx then
  title="LibraryX"
  local lx=r.ui.libraryx
  local F=require("readerx_library_features")
  action("library_open",t("Открыть библиотеку","Open library"),function()
   self:forceClose();lx:openLibrary()
  end)
  nav("library_shelves",t("Умные полки","Smart shelves"),"library_shelves",nil,t("Динамические подборки и сохранённые фильтры","Dynamic collections and saved filters"))
  nav("library_network",t("Сетевая библиотека (OPDS)","Network library (OPDS)"),"library_network",nil,F.available(lx) and t("Каталоги, поиск, загрузки","Catalogs, search, downloads") or t("Требуется плагин OPDS","OPDS plugin required"))
  nav("library_series",t("Книжные серии","Book series"),"library_series",nil,t("Прогресс, следующий том","Progress, next volume"))
  action("library_folder",t("Папка библиотеки","Library folder"),function() lx:chooseLibraryRoot() end,lx:getLibraryRoot() or t("Не выбрана","Not selected"))
  action("library_scan",t("Обновить библиотеку","Update library"),function() self:forceClose();lx:scanLibrary(false) end,t("Добавить новые и изменённые книги","Index new and changed books"))
  nav("library_settings",t("Оформление и настройки каталога","Catalog appearance and settings"),"library_settings")
 elseif route:match("^library_") and (r.libraryx or r.ui.libraryx) then
  local lx=r.libraryx or r.ui.libraryx
  local S=require("libraryxsettings")
  local function put(k,x)
   S.set(k,x)
   if lx.library_ui then lx.library_ui:refreshRoot() end
  end
  local function flag(k,ru,en,desc)
   toggle(k,t(ru,en),S.get(k),function(x)put(k,x)end,desc)
  end
  local function percent(k,ru,en,lo,hi)
   number(k,t(ru,en),S.get(k),lo,hi,5,"%",function(x)put(k,x)end)
  end
  local function enum(k,ru,en,vals)
   local opts={};for _,x in ipairs(vals)do opts[#opts+1]={key=x,label=tostring(x)}end
   choice(k,t(ru,en),S.get(k),opts,function(x)put(k,x)end)
  end
  local function edit(label,value,apply)
   local dialog
   dialog=require("ui/widget/inputdialog"):new{title=label,input=value,buttons={{
    {text=t("Отмена","Cancel"),callback=function()UI:close(dialog)end},
    {text=t("Сохранить","Save"),callback=function()
     apply(dialog:getInputText());UI:close(dialog);v:refresh()
    end},
   }}}
   UI:show(dialog);dialog:onShowKeyboard()
  end
  local function chooseFolder()
   UI:show(require("ui/widget/pathchooser"):new{title=t("Папка библиотеки","Library folder"),
    path=lx:getLibraryRoot() or G_reader_settings:readSetting("home_dir") or Device.home_dir or "/",
    select_directory=true,select_file=false,show_files=false,
    onConfirm=function(path)lx:setLibraryRoot(path);G_reader_settings:flush();v:refresh()end})
  end
  local F=require("readerx_library_features")
  local function config()return F.load()end
  local function putFeature(c)
   F.save(c)
   if lx.library_ui then F.refreshRoot(lx.library_ui) end
   v:refresh()
  end
  local function useFeature(fn)
   local ui=F.uiFor(lx)
   self:forceClose()
   return fn(ui)
  end
  if route=="library_shelves" then
   title=t("Умные полки","Smart shelves")
   local c=config()
   action("shelves_open",t("Открыть умные полки","Open smart shelves"),function()useFeature(F.showShelves)end,t("Подборки и количество книг","Collections and book counts"))
   toggle("shelf_home",t("Отдельные полки на главной","Pin individual shelves"),c.home,function(x)c.home=x;putFeature(c)end,
    t("Общий пункт «Умные полки» остаётся всегда","The Smart shelves entry always remains"))
   section(t("ВИДИМОСТЬ И ПОРЯДОК","VISIBILITY AND ORDER"))
   for i,id in ipairs(c.order) do
    nav("shelf:"..id,F.label(id),"library_shelf",{id=id},c.hidden[id] and t("Скрыта","Hidden") or (t("Место ","Position ")..i))
   end
   section(t("СОХРАНЁННЫЕ ФИЛЬТРЫ","SAVED FILTERS"))
   if #c.saved==0 then note("saved_empty",t("Нет сохранённых полок","No saved shelves"),t("Выставь фильтры или поиск в LibraryX, затем сохрани их как полку.","Set filters or search in LibraryX, then save them as a shelf.")) end
   for i,saved in ipairs(c.saved) do nav("saved:"..i,saved.name,"library_saved_shelf",{name=saved.name},saved.unread and t("Только непрочитанные","Unread only") or t("Сохранённые условия","Saved conditions")) end
   action("shelf_save",t("Сохранить текущие фильтры как полку","Save current filters as shelf"),function()useFeature(F.saveFilter)end)
  elseif route=="library_shelf" then
   local c=config();local index
   for i,id in ipairs(c.order) do if id==a.id then index=i;break end end
   title=F.label(a.id)
   if index then
    toggle("shelf_visible",t("Показывать полку","Show shelf"),not c.hidden[a.id],function(x)c.hidden[a.id]=not x;putFeature(c)end)
    note("shelf_position",t("Позиция в списке","List position"),tostring(index).." / "..#c.order)
    action("shelf_up",t("Переместить выше","Move earlier"),function()c.order[index],c.order[index-1]=c.order[index-1],c.order[index];putFeature(c)end,nil,index>1)
    action("shelf_down",t("Переместить ниже","Move later"),function()c.order[index],c.order[index+1]=c.order[index+1],c.order[index];putFeature(c)end,nil,index<#c.order)
    action("shelf_open",t("Открыть полку","Open shelf"),function()useFeature(function(ui)F.openShelf(ui,a.id)end)end)
   end
  elseif route=="library_saved_shelf" then
   local c=config();local saved,index
   for i,x in ipairs(c.saved) do if x.name==a.name then saved=x;index=i;break end end
   title=a.name or t("Полка","Shelf")
   if saved then
    toggle("shelf_unread",t("Только непрочитанные","Unread only"),saved.unread,function(x)saved.unread=x;putFeature(c)end)
    action("saved_open",t("Открыть полку","Open shelf"),function()useFeature(function(ui)F.openShelf(ui,"saved",saved)end)end)
    action("saved_delete",t("Удалить полку","Delete shelf"),function()
     self:confirm(t("Удалить только сохранённые условия? Книги останутся.","Delete only saved conditions? Books remain."),function()table.remove(c.saved,index);putFeature(c);v:back()end)
    end)
   else note("saved_missing",t("Полка удалена","Shelf removed")) end
  elseif route=="library_network" then
   title=t("Сетевые библиотеки и хранилища","Network libraries and storage")
   local c=config();local available=F.available(lx)
   note("opds_status",available and t("Штатный OPDS доступен","Native OPDS available") or t("OPDS недоступен","OPDS unavailable"),
    available and t("Адреса и авторизация хранятся в KOReader","Addresses and authentication are stored by KOReader") or t("Включи OPDS в управлении плагинами KOReader и перезапусти","Enable OPDS in KOReader plugin management and restart"))
   action("remote_storage",t("Сетевые хранилища","Network storage"),function()useFeature(require("libraryxremoteui").show)end,t("Общий индекс облачных книг, загрузка по запросу и локальный кэш","Unified cloud catalog, on-demand download and local cache"))
   action("opds_open",t("Открыть сетевые каталоги","Open network catalogs"),function()useFeature(F.openNetwork)end,t("Выбор сервера, поиск и загрузки","Select a server, search and download"),available)
   action("opds_add",t("Добавить каталог","Add catalog"),function()useFeature(function(ui)F.openNetwork(ui,nil,true)end)end,t("Адрес OPDS и учётные данные (при необходимости)","OPDS address and optional credentials"),available)
   action("opds_sync",t("OPDS сервера синхронизации","Sync server OPDS"),function()useFeature(F.addSyncCatalog)end,t("Подключить общий каталог CrossPoint; пароль вводится вручную","Connect CrossPoint catalog; enter password manually"),available)
   toggle("opds_root",t("Загрузки в папку LibraryX","Downloads to LibraryX folder"),c.opds_root,function(x)
    if x and not lx:getLibraryRoot() then self:info(t("Сначала выбери папку библиотеки.","Choose the library folder first."));return end
    c.opds_root=x;putFeature(c)
   end,t("При открытии OPDS выбирает папку библиотеки","Selects the library folder when OPDS opens"))
   action("opds_folder",t("Папка библиотеки","Library folder"),chooseFolder,lx:getLibraryRoot() or t("Не выбрана","Not selected"))
   note("opds_download_dir",t("Текущая папка загрузки KOReader","Current KOReader download folder"),G_reader_settings:readSetting("download_dir") or t("Как в KOReader","KOReader default"))
   action("opds_reindex",t("Добавить загруженные книги в индекс","Index downloaded books"),function()self:forceClose();lx:scanLibrary(false)end,
    G_reader_settings:isTrue("readerx_library_download_pending") and t("Есть новые загрузки","New downloads pending") or t("Обновить локальный каталог","Update local catalog"))
   note("opds_scope",t("Сеть отдельно от синхронизации","Network separate from sync"),t("OPDS не меняет сервер Deluxe-Sync и не отправляет позицию чтения.","OPDS does not change Deluxe-Sync or push reading position."))
  elseif route=="library_series" then
   title=t("Книжные серии","Book series")
   local c=config()
   action("series_current",t("Открыть серию текущей книги","Open current book series"),function()self:forceClose();F.openCurrentSeries(lx)end,nil,lx.ui.document~=nil)
   toggle("offer_next",t("Предлагать следующий том","Offer next volume"),c.offer_next,function(x)c.offer_next=x;putFeature(c)end,
    t("После явной отметки прочтения; при надёжной нумерации","After explicit completion; when numbering is reliable"))
   note("series_scope",t("Данные локального индекса","Local index data"),t("Пропуск номера — предположение. При неоднозначном порядке следующий том не выбирается автоматически.","A numbering gap is an inference. Ambiguous order disables automatic selection."))
  elseif route=="library_settings" then
   title=t("Настройки библиотеки","Library settings")
   nav("library_shelves",t("Умные полки","Smart shelves"),"library_shelves",nil,t("Подборки, порядок и сохранённые фильтры","Collections, order and saved filters"))
   nav("library_network",t("Сетевые библиотеки и хранилища","Network libraries and storage"),"library_network",nil,t("OPDS, облачные книги и загрузки","OPDS, cloud books and downloads"))
   nav("library_series",t("Книжные серии","Book series"),"library_series",nil,t("Прогресс и следующий том","Progress and next volume"))
   section(t("КАТАЛОГ И ОФОРМЛЕНИЕ","CATALOG AND APPEARANCE"))
   action("library_root",t("Папка библиотеки","Library folder"),chooseFolder,lx:getLibraryRoot() or t("Не выбрана","Not selected"))
   nav("library_list",t("Список книг","Book list"),"library_list",nil,t("Плотность, шрифт, сведения о книгах","Density, font and metadata"))
   nav("library_details",t("Карточка книги","Book details"),"library_details",nil,t("Обложка, заголовок, описание","Cover, title and description"))
   nav("library_navigation",t("Навигация","Navigation"),"library_navigation")
   nav("library_index",t("Индексация","Indexing"),"library_index")
   nav("library_language",t("Язык библиотеки","Library language"),"library_language")
   nav("cloud_backups",t("Облачные бэкапы ReaderX","ReaderX cloud backups"),"cloud_backups",nil,t("Доступно и без открытой книги","Available without an open book"))
   if not self.library_only then nav("suite_updates",t("Обновление ReaderX Suite","ReaderX Suite update"),"updates")
   else note("suite_updates",t("Обновление ReaderX Suite","ReaderX Suite update"),t("Открой книгу и раздел обновлений ReaderX.","Open a book and the ReaderX update page.")) end
   note("library_version","LibraryX 2.2.0",t("В составе ReaderX Suite","Included in ReaderX Suite"))
   action("library_reset",t("Сбросить настройки библиотеки","Reset library settings"),function()
    self:confirm(t("Сбросить параметры каталога LibraryX? Книги, индекс и сохранённые полки не удаляются.","Reset LibraryX catalog settings? Books, index and saved shelves are not deleted."),function()
     S.resetAll();if lx.library_ui then lx.library_ui:refreshRoot() end
    end,t("Сбросить","Reset"))
   end)
  elseif route=="library_list" then
   title=t("Список книг","Book list")
   local opts={{key="auto",label=t("Автоматически","Automatic")}}
   for n=3,10 do opts[#opts+1]={key=n,label=tostring(n)..t(" книг на экране"," books per screen")}end
   choice("list_density",t("Плотность списка","List density"),S.get("list_density"),opts,function(x)put("list_density",x)end)
   percent("list_font_scale","Размер текста","Text size",80,120)
   section(t("СВЕДЕНИЯ О КНИГЕ","BOOK METADATA"))
   flag("list_show_genres","Жанры","Genres")
   flag("list_show_language","Язык книги","Book language")
   flag("list_show_series_index","Номер в серии","Series index")
   flag("list_show_file_info","Сведения о файле","File information")
  elseif route=="library_details" then
   title=t("Карточка книги","Book details")
   percent("details_body_scale","Размер описания","Description size",70,130)
   percent("details_title_scale","Размер заголовка","Title size",80,130)
   percent("details_cover_scale","Размер обложки","Cover size",60,110)
   section(t("СВЕДЕНИЯ О КНИГЕ","BOOK METADATA"))
   flag("details_show_genres","Жанры","Genres")
   flag("details_show_metadata","Метаданные","Metadata")
   flag("details_show_path","Путь к файлу","File path")
  elseif route=="library_navigation" then
   title=t("Навигация библиотеки","Library navigation")
   flag("show_alphabet","Алфавитный указатель","Alphabet index")
   enum("first_letter_threshold","Порог группировки по первой букве","First-letter grouping threshold",{-1,512,2048,16384})
   enum("library_page_limit","Книг на странице каталога","Catalog page limit",{50,100,250,500,1000})
   flag("filter_list","Фильтры в списке","List filters")
   flag("tap_read","Открывать книгу одним тапом","Tap to read")
   flag("hide_duplicates","Скрывать дубликаты","Hide duplicates")
   flag("cyrillic_first","Кириллица первой","Cyrillic first")
   nav("rename_categories",t("Названия категорий","Category names"),"library_categories")
  elseif route=="library_categories" then
   title=t("Названия категорий","Category names")
   local repo=require("libraryrepo").new()
   local specs=repo:listFavoriteCollections();repo.storage:close()
   local L=require("libraryxi18n").t
   for _,spec in ipairs(specs)do
    local slug,label=spec.slug,L(spec.label)
    local current=S.get("category_names")[slug] or label
    action("category:"..slug,label,function()
     edit(label,current,function(x)
      local names=S.get("category_names");names[slug]=x;put("category_names",names)
     end)
    end,current)
   end
  elseif route=="library_index" then
   title=t("Индексация","Indexing")
   flag("scan_on_open","Сканировать при открытии","Scan on open")
   flag("scan_simple","Упрощённое сканирование","Simple scan")
   flag("author_nickname","Псевдонимы авторов","Author nicknames")
   flag("scan_aliases","Учитывать алиасы авторов","Scan author aliases")
   action("aliases_path",t("Файл алиасов","Aliases file"),function()edit(t("Файл алиасов","Aliases file"),S.get("aliases_path"),function(x)put("aliases_path",x)end)end,S.get("aliases_path"))
   flag("scan_hidden","Скрытые файлы","Hidden files")
   flag("scan_nomedia","Сканировать папки .nomedia","Scan .nomedia folders")
   action("scan_exclude",t("Исключения сканирования","Scan exclusions"),function()edit(t("Исключения сканирования","Scan exclusions"),S.get("scan_exclude"),function(x)put("scan_exclude",x)end)end,S.get("scan_exclude"))
   section(t("ОБНОВЛЕНИЕ ИНДЕКСА","INDEX MAINTENANCE"))
   action("scan_now",t("Обновить библиотеку","Update library"),function()self:forceClose();lx:scanLibrary(false)end)
   action("full_rescan",t("Полное пересканирование","Full rescan"),function()
    self:confirm(t("Выполнить полное пересканирование библиотеки?","Perform a full library rescan?"),function()self:forceClose();lx:scanLibrary(true)end)
   end)
  elseif route=="library_language" then
   title=t("Язык библиотеки","Library language")
   for _,opt in ipairs{{"system",t("Системный","System")},{"ru","Русский"},{"en","English"}}do
    local value,label=opt[1],opt[2]
    toggle("language:"..value,label,S.get("language")==value,function()put("language",value)end)
   end
   note("language_scope",t("Язык каталога","Catalog language"),t("Общие настройки Suite используют язык KOReader.","Shared Suite settings follow the KOReader language."))
  end
 elseif route=="layout" then
  title=t("Интерфейс чтения","Reading interface")
  toggle("enabled",t("Колонтитулы ReaderX","ReaderX reading layout"),r.enabled,function(x) r.enabled=x;save("enabled",x);r:sync() end,t("В постраничном режиме FB2/EPUB и других поддерживаемых книг","In paginated supported books"))
  choice("scale",t("Размер служебного текста","Status text size"),r.scale,{
   {key=80,label=t("Мелкий","Small")},{key=100,label=t("Обычный","Normal")},{key=130,label=t("Крупный","Large")}},
   function(x) r.scale=x;save("scale",x);r:freeText();if r.active then r:reflow() end end)
  nav("bars",t("Конструктор колонтитулов","Bar composer"),"bars",nil,t("Элементы, порядок, видимость и разделители","Elements, order, visibility and separators"))
  nav("footer_actions",t("Нажатия на нижнюю панель","Footer gestures"),"footer_actions",nil,t("Тап и удержание на линейке и строке состояния","Tap and hold on ruler and status line"))
  nav("spacing",t("Отступы и поля колонтитулов","Header and footer spacing"),"spacing")
  toggle("subchapters",t("Отметки подглав на шкале","Subchapter ticks"),r.subchapter_ticks,function(x)
   r.subchapter_ticks=x;save("subchapter_ticks",x);r.chapter_marker_cache=nil;r:refresh(true)
  end)
  if r.onyx_rotation then
   toggle("onyx_system_rotation",t("Системный поворот Onyx","Onyx system rotation"),r.onyx_system_rotation,
    function(x)r:setOnyxSystemRotation(x)end,t("Для кнопки 180°. Экспериментальный режим через прошивку Onyx.","For the 180° button. Experimental vendor rotation."))
  end
  section(t("ИНДИКАТОРЫ","INDICATORS"))
  toggle("wifi_indicator",t("Wi-Fi","Wi-Fi"),r.show_wifi,function(x) r.show_wifi=x;save("show_wifi",x);r:refresh(true) end)
  toggle("sync_indicator",t("Состояние синхронизации","Sync status"),r.show_sync,function(x) r.show_sync=x;save("show_sync",x);r:refresh(true) end)
  action("layout_preview",t("Посмотреть страницу","Preview page"),function() v:enterPreview() end)
 elseif route=="bars" or route=="bars_group" then
  local B=require("readerxbars")
  local c=B.normalize(r.bars)
  local ru=self:t("ru","en")=="ru"
  local function put() r:setBars(c);v:refresh() end
  if route=="bars" then
   title=t("Конструктор колонтитулов","Bar composer")
   toggle("custom_bars",t("Собственная компоновка","Custom layout"),r.bars~=nil,function(on) r:setBars(on and c or nil) end,
    t("Выключено — прежний интерфейс ReaderX","Off — original ReaderX layout"))
   if r.bars then
    toggle("bar_header",t("Верхняя строка","Header"),c.header,function(x)c.header=x;put()end)
    toggle("bar_ruler",t("Линейка прогресса","Progress ruler"),c.ruler,function(x)c.ruler=x;put()end)
    toggle("bar_status",t("Нижняя строка","Status line"),c.status,function(x)c.status=x;put()end)
    choice("bar_separator",t("Разделитель","Separator"),c.separator,{{key="dot",label="·"},{key="space",label=t("Пробел","Space")},{key="bar",label="|"},{key="dash",label="—"}},function(x)c.separator=x;put()end)
    for _,band in ipairs{{"upper",t("ВЕРХНЯЯ СТРОКА","HEADER")},{"lower",t("НИЖНЯЯ СТРОКА","FOOTER")}} do
     section(band[2])
     for i,label in ipairs{t("Слева","Left"),t("По центру","Center"),t("Справа","Right")} do
      local names={}
      for _,id in ipairs(c[band[1]][i]) do names[#names+1]=B.label(id,ru) end
      nav(band[1]..i,label,"bars_group",{band=band[1],group=i},#names>0 and table.concat(names,", ") or t("Пусто","Empty"))
     end
    end
    action("bar_preview",t("Посмотреть страницу","Preview page"),function()v:enterPreview()end)
    action("bar_default",t("Вернуть исходную компоновку","Reset layout"),function()r:setBars(nil);v:refresh()end)
   end
  else
   title=t("Элементы колонтитула","Bar elements")
   local band,i=a.band,a.group;local group=c[band][i];local used={}
   for _,g in ipairs(c[band]) do for _,id in ipairs(g) do used[id]=true end end
   for j,id in ipairs(group) do
    local n=j;local key=id
    note("bar_element_"..n,B.label(key,ru))
    if n>1 then action("bar_up_"..n,t("Выше / левее","Move earlier"),function()group[n],group[n-1]=group[n-1],group[n];put()end) end
    if n<#group then action("bar_down_"..n,t("Ниже / правее","Move later"),function()group[n],group[n+1]=group[n+1],group[n];put()end) end
    action("bar_remove_"..n,t("Убрать элемент","Remove element"),function()table.remove(group,n);put()end)
   end
   local options={}
   for _,f in ipairs(B.fields) do if not used[f[1]] then options[#options+1]={key=f[1],label=B.label(f[1],ru)} end end
   if #group<6 and #options>0 then action("bar_add",t("Добавить элемент","Add element"),function()
    self:choice(v,t("Новый элемент","New element"),options,nil,function(id)group[#group+1]=id;put()end)
   end) end
   note("bar_help",t("Элемент можно использовать один раз в каждой строке. Недоступные данные скрываются.","Each item may occur once in each bar. Unavailable data is hidden."))
  end
 elseif route=="footer_actions" then
  title=t("Нажатия на нижнюю панель","Footer gestures")
  local F=require("readerxfooteractions")
  local labels={progress=t("Перейти к позиции касания","Jump to tapped position"),skim=t("Листание с кнопками","Skim dialog"),
   light=t("Настройки подсветки","Frontlight settings"),quick=t("Быстрое меню","Quick menu"),menu=t("Главное меню","Main menu"),
   settings=t("Настройки нижней панели","Footer settings"),none=t("Нет действия","No action")}
  local items={}
  for _,id in ipairs(F.actions) do items[#items+1]={key=id,label=labels[id]} end
  for _,group in ipairs{{"ruler",t("ЛИНЕЙКА ПРОГРЕССА","PROGRESS RULER")},{"status",t("СТРОКА СОСТОЯНИЯ","STATUS LINE")}} do
   section(group[2])
   for _,gesture in ipairs{{"tap",t("Короткое нажатие","Tap")},{"hold",t("Длительное нажатие","Hold")}} do
    local k=group[1].."_"..gesture[1]
    choice(k,gesture[2],r.footer_actions[k],items,function(x)r:setFooterAction(k,x)end)
   end
  end
  note("footer_scope",t("Только нижняя панель ReaderX","ReaderX footer only"),t("Остальные зоны касания и выделение текста сохраняются.","Other tap zones and text selection remain unchanged."))
  action("footer_reset",t("Восстановить стандартные действия","Reset footer gestures"),function()
   self:confirm(t("Сбросить четыре назначения нижней панели?","Reset the four footer assignments?"),function()
    for k,x in pairs(F.defaults) do r:setFooterAction(k,x) end
   end)
  end)
 elseif route=="spacing" then
  title=t("Отступы колонтитулов","Reading layout spacing")
  for _,f in ipairs{{"top_edge",t("Верхняя строка от края","Header inset")},{"top_gap",t("От верхней строки до текста","Header to text")},{"bottom_gap",t("От текста до нижней панели","Text to footer")},{"bottom_edge",t("Нижняя строка от края","Footer inset")}} do
   local k=f[1]
   number(k,f[2],r.spacing[k] or 0,0,48,1,nil,function(x) r:setSpacing(k,x) end,nil,
    r.spacing[k]==nil and (k=="top_gap" or k=="bottom_gap") and t("Как в KOReader","Native") or nil)
  end
  action("spacing_reset",t("Сбросить отступы","Reset spacing"),function()
   self:confirm(t("Вернуть исходные отступы колонтитулов?","Restore default layout spacing?"),function()
    r.spacing={};for _,k in ipairs{"top_edge","bottom_edge","top_gap","bottom_gap"} do G_reader_settings:delSetting("readerx_"..k) end
    G_reader_settings:flush();if r.active then r:reflow() end
   end)
  end)
  action("spacing_preview",t("Посмотреть страницу","Preview page"),function() v:enterPreview() end)
 elseif route=="text" then
  title=t("Оформление текста","Text appearance")
  if self:styleReady() then
   nav("chapter_break",t("Разрывы страниц и начало главы","Chapter page breaks"),"chapter_break",nil,t("Том, часть и первая глава вместе или раздельно","Group consecutive volume, part and chapter headings or split"))
  elseif r.legacy_styles then
   note("chapter_break_legacy",t("Подключён старый CrossReader","Legacy CrossReader is active"),t("Отключи отдельный CrossReader Styles, чтобы использовать встроенные настройки ReaderX.","Disable the separate CrossReader Styles plugin to use integrated ReaderX styles."))
  end
  section(t("ТИПОГРАФИКА","TYPOGRAPHY"))
  local fields=Typography.fields(r)
  for _,f in ipairs(fields) do
   if f.key=="font_size" or f.key=="line_spacing" then
    number(f.key,f.label,f.value,f.min,f.max,f.step,f.unit,f.apply)
   end
  end
  if #fields>0 then nav("margins",t("Поля текста","Text margins"),"margins") end
  section(t("СТИЛИ ЭЛЕМЕНТОВ","ELEMENT STYLES"))
  if self:styleReady() then
   for _,f in ipairs(s:settingsSections()) do nav(f.key,f.label,"style",{section=f.key}) end
   nav("style_apply",t("Применение и предпросмотр","Apply and preview"),"style_apply",nil,nil,nil,self:styleStatus())
   nav("style_presets",t("Профили оформления","Style presets"),"profiles")
  elseif s and r.legacy_styles and s.openEditor then
   action("legacy_styles",t("Редактор установленного CrossReader","Installed CrossReader editor"),function() s:openEditor() end,t("Отдельный плагин; старый интерфейс.","Separate plugin; legacy interface."))
  else note("unsupported",t("Стили FB2/EPUB недоступны","FB2/EPUB styles unavailable"),t("В этом формате доступна только штатная типографика.","Only native typography is available for this format.")) end
 elseif route=="chapter_break" and self:styleReady() then
  title=t("Разрывы страниц","Chapter page breaks")
  for _,f in ipairs(s:settingsFields("heading")) do
   if f.key=="page_start" then
    for _,item in ipairs(f.choices) do
     local selected=item.key
     row("break:"..selected,item.label,{toggle=f.value==selected,action=function()
      s:settingsApply("heading","page_start",selected);v:refresh()
     end})
    end
   end
  end
  draftActions()
 elseif route=="margins" then
  title=t("Поля текста","Text margins")
  for _,f in ipairs(Typography.fields(r)) do if f.key:match("^margin_") then number(f.key,f.label,f.value,f.min,f.max,f.step,f.unit,f.apply) end end
  action("margin_preview",t("Посмотреть страницу","Preview page"),function() v:enterPreview() end)
 elseif route=="style" and self:styleReady() then
  local sec=a.section
  title=t("Стиль текста","Text style")
  for _,f in ipairs(s:settingsSections()) do if f.key==sec then title=f.label end end
  for _,f in ipairs(s:settingsFields(sec)) do
   local key,spec=f.key,f.spec
   local apply=function(x) s:settingsApply(sec,key,x) end
   if spec[1]=="bool" then toggle(key,f.label,f.value,apply)
   elseif spec[1]=="number" then
    local unit=(key=="size" or key=="left" or key=="right") and "%" or " em"
    number(key,f.label,f.value,spec[2],spec[3],spec[4],unit,apply)
   elseif spec[1]=="font" then
    nav("font",f.label,"fonts",{section=sec},f.display)
   elseif f.choices then choice(key,f.label,f.value,f.choices,apply) end
  end
  nav("style_apply",t("Применение и предпросмотр","Apply and preview"),"style_apply",nil,nil,nil,self:styleStatus())
 elseif route=="fonts" and self:styleReady() then
  title=t("Шрифт элемента","Element font")
  local names=s:settingsFontNames(a.section) or {}
  table.insert(names,1,"")
  for i,name in ipairs(names) do
   local current=s.draft[a.section].font==name
   row("font:"..i,name=="" and t("Как в книге","Inherit from book") or name,{toggle=current,action=function()
    if s:settingsApply(a.section,"font",name) then v:back() end
   end})
  end
 elseif route=="style_apply" and self:styleReady() then
  title=t("Применение оформления","Apply styles");draftActions()
 elseif route=="close_draft" and self:styleReady() then
  title=t("Оформление не сохранено","Unsaved styles")
  note("draft",t("Сохранить изменения перед выходом?","Save style changes before leaving?"))
  action("close_book",t("Сохранить для книги и выйти","Save for this book and exit"),function() if s:_commit("book") then self:forceClose() end end)
  action("close_global",t("Сохранить для всех и выйти","Save globally and exit"),function()
   self:confirm(t("Заменить общий профиль оформления?","Replace the global style?"),function() if s:_commit("global") then self:forceClose() end end)
  end)
  action("close_discard",t("Отменить изменения и выйти","Discard changes and exit"),function()
   s:_revert();if not s.preview_active then self:forceClose() end
  end)
  action("close_cancel",t("Продолжить настройку","Continue editing"),function() v:back() end)
 elseif route=="zones" and z then
  title=t("Зоны касания","Tap zones")
  toggle("grid_enabled",t("Использовать сетку 3 × 3","Enable 3 × 3 grid"),z.enabled,function(x) z.enabled=x;z:_save() end,nil,Device:isTouchDevice())
  nav("footer_actions",t("Нажатия на нижнюю панель","Footer gestures"),"footer_actions")
  section(t("СХЕМА · ВЫБЕРИ ЗОНУ","MAP · SELECT A ZONE"))
  rows[#rows+1]={kind="zonegrid",zones=z.zones,sizes=z.sizes,short=function(i) return z:_shortActionName(z.profile.short[i]) end,
   name=function(i) return z:_actionName(z.profile.short[i]) end,choose=function(i) v:push("zone_action",{index=i}) end}
  nav("zone_sizes",t("Размеры зон","Zone sizes"),"zone_sizes",nil,t("Четыре границы в процентах экрана","Four screen boundaries in percent"))
  action("zone_test",t("Проверить тапы на весь экран","Test full-screen taps"),function() self:testZones(v) end)
  nav("zone_assignments",t("Все назначения","All assignments"),"zone_assignments")
  if z.ui.crossreadersync then nav("hold",t("Длительное нажатие для синхронизации","Long press to sync"),"zone_hold",nil,nil,nil,z.hold_zone==0 and t("Выкл.","Off") or tostring(z.hold_zone)) end
 elseif route=="zone_sizes" and z then
  title=t("Размеры зон","Zone sizes")
  rows[#rows+1]={kind="zonegrid",zones=z.zones,sizes=z.sizes,short=function(i) return z:_shortActionName(z.profile.short[i]) end,
   name=function(i) return z:_actionName(z.profile.short[i]) end,choose=function(i) v:push("zone_action",{index=i}) end}
  for _,f in ipairs{{"left",t("Левый столбец","Left column")},{"right",t("Правый столбец","Right column")},{"top",t("Верхний ряд","Top row")},{"bottom",t("Нижний ряд","Bottom row")}} do
   local k=f[1];local max=math.floor(100-z.zones.MIN_CENTER-z.sizes[z.zones.OPPOSITE[k]])
   number(k,f[2],math.floor(z.sizes[k]+.5),z.zones.MIN_EDGE,max,1,"%",function(x) z:_setSizes(z.zones.setSize(z.sizes,k,x)) end,nil,fmt(z.sizes[k]).."%")
  end
  note("center",t("Центральная область","Center area"),fmt(100-z.sizes.left-z.sizes.right).."% × "..fmt(100-z.sizes.top-z.sizes.bottom).."%")
  action("zone_reset",t("Вернуть равные трети","Reset equal thirds"),function()
   self:confirm(t("Сбросить только размеры, сохранив назначения?","Reset sizes only, keeping assignments?"),function() z:_setSizes(z.zones.DEFAULT_SIZES) end)
  end)
 elseif route=="zone_assignments" and z then
  title=t("Назначения зон","Zone assignments")
  for i=1,9 do local index=i
   nav("zone:"..i,t("Зона ","Zone ")..i,"zone_action",{index=index},z:_actionName(z.profile.short[i]))
  end
 elseif route=="zone_hold" and z then
  title=t("Удержание для синхронизации","Hold to sync")
  for i=0,9 do local n=i
   row("hold:"..i,i==0 and t("Выключено","Off") or t("Зона ","Zone ")..i,{toggle=z.hold_zone==i,action=function()
    z.hold_zone=n;z._energy_hold_consumed=false;G_reader_settings:saveSetting("crossreader_energy_sync_hold_zone",n);G_reader_settings:flush()
    z:_registerEnergyHold();v:back()
   end})
  end
 elseif route=="zone_action" and z then
  title=t("Зона ","Zone ")..a.index
  note("current",t("Текущее действие","Current action"),z:_actionName(z.profile.short[a.index]))
  local depth=#v.stack-1
  local function selectAction(id)
   z.profile.short[a.index]=id;z:_save();v:popTo(depth)
  end
  row("none",t("Нет действия","No action"),{toggle=z.profile.short[a.index]==0,action=function() selectAction(0) end})
  for _,g in ipairs(self:zoneCategories(z)) do
   nav(g.key,g.label,"action_group",{title=g.label,items=g.actions,label=function(id) return z:_actionName(id) end,
    selected=z.profile.short[a.index],apply=selectAction})
  end
 elseif route=="quick" and z then
  nav("action_extensions",t("Дополнительные действия и цепочки","Extended actions and sequences"),"action_extensions")
  title=t("Быстрая панель","Quick panel")
  section(t("РАСКЛАДКА · ВЫБЕРИ КНОПКУ","LAYOUT · SELECT A BUTTON"))
  rows[#rows+1]={kind="quickgrid",model=z.quick_model,config=z.quick_menu,path=z.path,
   name=function(a2) return z:settingsQuickLabel(a2) end,choose=function(ri,ci) v:push("quick_cell",{row=ri,col=ci}) end}
  nav("quick_rows",t("Ряды и позиции","Rows and positions"),"quick_rows",nil,nil,nil,tostring(#z.quick_menu.rows))
  nav("quick_appearance",t("Внешний вид и положение","Appearance and position"),"quick_appearance")
  action("quick_preview",t("Предпросмотр на странице","Preview on page"),function() self:previewPanel(v) end)
  action("quick_reset",t("Восстановить стандартную раскладку","Restore default layout"),function()
   self:confirm(t("Заменить все кнопки и параметры панели стандартными?","Replace all buttons and panel settings with defaults?"),function() z:_setQuickMenu(z.quick_model.default()) end)
  end)
  local old=G_reader_settings:readSetting("crossreader_quick_menu_v1")
  if type(old)=="table" then action("quick_import",t("Перенести старые кнопки","Import old buttons"),function()
   local model,n=z.quick_model.fromLegacy(old)
   self:confirm(t("Заменить раскладку? Не поместятся кнопок: ","Replace layout? Unfitted buttons: ")..n,function() z:_setQuickMenu(model) end)
  end) end
 elseif route=="quick_appearance" and z then
  title=t("Внешний вид панели","Panel appearance")
  local q=z.quick_menu
  local function apply(k) return function(x) z:_setQuickMenu(z.quick_model.set(z.quick_menu,k,x)) end end
  number("size",t("Размер кнопок","Button size"),q.size,42,90,1,nil,apply("size"))
  number("icon",t("Размер иконок","Icon size"),q.icon,32,70,1,"%",apply("icon"))
  choice("align",t("Выравнивание рядов","Row alignment"),q.align,{{key="left",label=t("Слева","Left")},{key="center",label=t("По центру","Center")},{key="right",label=t("Справа","Right")}},apply("align"))
  choice("anchor",t("Положение панели","Panel position"),q.anchor,{{key="tap",label=t("У касания","At tap")},{key="top",label=t("Сверху","Top")},{key="center",label=t("По центру","Center")},{key="bottom",label=t("Снизу","Bottom")}},apply("anchor"))
  toggle("keep_empty",t("Показывать пустые позиции","Keep empty positions"),q.keep_empty,apply("keep_empty"))
  rows[#rows+1]={kind="quickgrid",model=z.quick_model,config=q,path=z.path,name=function(a2) return z:settingsQuickLabel(a2) end,choose=function(ri,ci) v:push("quick_cell",{row=ri,col=ci}) end}
  action("quick_preview",t("Предпросмотр на странице","Preview on page"),function() self:previewPanel(v) end)
 elseif route=="action_extensions" or route=="macro_detail" then
  local A=require("readerxactions")
  if route=="action_extensions" then
   title=t("Дополнительные действия","Extended actions")
   section(t("ШТАТНЫЕ ДЕЙСТВИЯ KOREADER","NATIVE KOREADER ACTIONS"))
   note("native_hint",t("Создай профиль в штатном меню KOReader. Одно действие выполняется сразу, несколько открываются как штатное быстрое меню.","Create a profile in KOReader's native menu. One action executes directly; multiple actions open the native quick menu."))
   for i,name in ipairs(A.nativeSlots()) do
    local n=i;local choices={{key="",label=t("Не назначено","Unassigned")}}
    for _,c in ipairs(A.nativeChoices(r)) do choices[#choices+1]=c end
    choice("native_slot_"..n,t("Действие ","Action ")..n,name,choices,function(x)A.setNative(n,x)end,nil,#choices>1 or name~="")
   end
   section(t("УПРАВЛЯЕМЫЕ ЦЕПОЧКИ","CONTROLLED SEQUENCES"))
   for i,m in ipairs(A.macros()) do nav("macro_"..i,m.name or (t("Цепочка ","Sequence ")..i),"macro_detail",{index=i},t("Шагов: ","Steps: ")..#m.steps) end
  else
   local n=a.index;local m=A.macros()[n]
   title=m.name or t("Цепочка ","Sequence ")..n
   local function put()A.setMacro(n,m);v:refresh()end
   action("macro_name",t("Название","Name"),function()
    local d;d=require("ui/widget/inputdialog"):new{title=t("Название цепочки","Sequence name"),input=m.name or "",allow_newline=false,
     buttons={{{text=t("Отмена","Cancel"),callback=function()UI:close(d)end},{text=t("Сохранить","Save"),is_enter_default=true,callback=function()
      m.name=d:getInputText();UI:close(d);put()
     end}}}}
    UI:show(d);d:onShowKeyboard()
   end)
   for i,id in ipairs(m.steps) do
    local j=i
    note("macro_step_"..i,i..". "..A.stepLabel(id))
    if i>1 then action("macro_up_"..i,t("Переместить выше","Move earlier"),function()m.steps[j],m.steps[j-1]=m.steps[j-1],m.steps[j];put()end)end
    action("macro_remove_"..i,t("Убрать шаг","Remove step"),function()table.remove(m.steps,j);put()end)
   end
   if #m.steps<6 then action("macro_add",t("Добавить шаг","Add step"),function()
    local c={};for _,f in ipairs(A.steps) do c[#c+1]={key=f[1],label=A.stepLabel(f[1])} end
    self:choice(v,t("Новый шаг","New step"),c,nil,function(id)m.steps[#m.steps+1]=id;put()end)
   end)end
   note("macro_hint",t("Сон, библиотека и история завершают цепочку. Синхронизация продолжает цепочку только после подтверждения отправки и выключения Wi-Fi.","Sleep, library and history terminate the sequence. Sync continues only after acknowledged push and verified Wi-Fi off."))
   action("macro_run",t("Выполнить","Run"),function()self:forceClose();A.runMacro(r,n)end,nil,#m.steps>0)
  end
 elseif route=="quick_rows" and z then
  title=t("Ряды и позиции","Rows and positions")
  for ri,rr in ipairs(z.quick_menu.rows) do nav("row:"..ri,t("Ряд ","Row ")..ri,"quick_row",{row=ri},nil,nil,tostring(#rr)) end
  action("add_row",t("+ Добавить ряд","+ Add row"),function()
   if z:_setQuickMenu(z.quick_model.addRow(z.quick_menu)) then v:push("quick_row",{row=#z.quick_menu.rows}) end
  end,nil,#z.quick_menu.rows<z.quick_model.MAX_ROWS)
 elseif route=="quick_row" and z and z.quick_menu.rows[a.row] then
  title=t("Ряд ","Row ")..a.row
  for ci,aa in ipairs(z.quick_menu.rows[a.row]) do nav("cell:"..ci,t("Кнопка ","Button ")..ci,"quick_cell",{row=a.row,col=ci},z:settingsQuickLabel(aa)) end
  action("add_cell",t("+ Добавить позицию","+ Add position"),function() z:_setQuickMenu(z.quick_model.addCell(z.quick_menu,a.row));v:refresh() end,nil,#z.quick_menu.rows[a.row]<z.quick_model.MAX_COLUMNS)
  action("remove_row",t("Удалить ряд","Remove row"),function()
   self:confirm(t("Удалить ряд со всеми его кнопками?","Remove this row and all its buttons?"),function() z:_setQuickMenu(z.quick_model.removeRow(z.quick_menu,a.row));v:back() end)
  end,nil,#z.quick_menu.rows>1)
 elseif route=="quick_cell" and z and z.quick_menu.rows[a.row] and z.quick_menu.rows[a.row][a.col] then
  title=t("Кнопка ","Button ")..a.row.."."..a.col
  local current=z.quick_menu.rows[a.row][a.col]
  note("current",t("Текущее действие","Current action"),z:settingsQuickLabel(current))
  nav("choose_action",t("Назначить действие","Assign action"),"quick_action",{row=a.row,col=a.col})
  local function move(delta)
   local old=z.quick_menu;local dest=z.quick_model.move(old,a.row,a.col,delta)
   if not dest then return end
   local slots,idx={},nil
   for ri,rr in ipairs(old.rows) do for ci in ipairs(rr) do slots[#slots+1]={ri,ci};if ri==a.row and ci==a.col then idx=#slots end end end
   local d=slots[idx+delta]
   if z:_setQuickMenu(dest) then
    a.row,a.col=d[1],d[2]
    local parent=v.stack[#v.stack-1]
    if parent and parent.route=="quick_row" then parent.args.row=d[1] end
    v:refresh()
   end
  end
  action("move_prev",t("Сдвинуть влево","Move left"),function() move(-1) end,nil,z.quick_model.move(z.quick_menu,a.row,a.col,-1)~=nil)
  action("move_next",t("Сдвинуть вправо","Move right"),function() move(1) end,nil,z.quick_model.move(z.quick_menu,a.row,a.col,1)~=nil)
  action("clear_cell",t("Очистить назначение","Clear action"),function() z:_setQuickMenu(z.quick_model.replace(z.quick_menu,a.row,a.col,"none"));v:refresh() end,nil,current~="none")
  action("delete_cell",t("Удалить позицию","Remove position"),function()
   self:confirm(t("Удалить позицию из ряда?","Remove this position?"),function() z:_setQuickMenu(z.quick_model.removeCell(z.quick_menu,a.row,a.col));v:back() end)
  end,nil,#z.quick_menu.rows[a.row]>1)
 elseif route=="quick_action" and z then
  title=t("Назначение кнопки ","Assign button ")..a.row.."."..a.col
  local current=z.quick_menu.rows[a.row][a.col];local depth=#v.stack-1
  local function apply(action_id)
   if z:_setQuickMenu(z.quick_model.replace(z.quick_menu,a.row,a.col,action_id)) then v:popTo(depth) end
  end
  row("none",t("Нет действия","No action"),{toggle=current=="none",action=function() apply("none") end})
  for _,g in ipairs(self:quickCategories(z)) do
   nav(g.key,g.label,"action_group",{title=g.label,items=g.actions,label=function(id) return z:settingsQuickLabel(id) end,selected=current,apply=apply})
  end
 elseif route=="action_group" then
  title=a.title
  for _,id in ipairs(a.items) do local selected=id
   row("action:"..tostring(id),a.label(id),{toggle=a.selected==id,action=function() a.apply(selected) end})
  end
 elseif route=="choice" then
  title=a.title
  for _,c in ipairs(a.choices) do row("choice:"..tostring(c.key),c.label,{toggle=a.current==c.key,action=function() a.apply(c.key);v:back() end}) end
 elseif route=="sync" then
  title=t("Синхронизация и Wi-Fi","Sync and Wi-Fi")
  local p=Sync.find(r.ui)
  nav("sync_status",t("Состояние синхронизации","Sync status"),"sync_status",nil,t("Журнал, очередь, позиции и возврат","History, queue, positions and rollback"))
  nav("deluxe",t("Серверы и Deluxe-Sync","Servers and Deluxe-Sync"),"deluxe",nil,t("Серверы, конфликты, очередь","Servers, conflicts and queue"),p~=nil)
  local identity=require("readerxdevice")
  section(t("ЭТО УСТРОЙСТВО","THIS DEVICE"))
  row("device_name",t("Имя устройства","Device name"),{arrow=true,value=identity.get(G_reader_settings,Device.model),
   desc=t("Имя передаётся при сохранении позиции. Пустое поле — модель устройства.","Sent with saved progress. Empty uses the device model."),
   action=function()
    local d
    d=require("ui/widget/inputdialog"):new{title=t("Имя устройства","Device name"),
     input=G_reader_settings:readSetting(identity.KEY) or "",input_hint=identity.get(G_reader_settings,Device.model),allow_newline=false,
     buttons={{{text=t("Отмена","Cancel"),id="close",callback=function() UI:close(d) end},
     {text=t("Сохранить","Save"),is_enter_default=true,callback=function()
      if not identity.set(G_reader_settings,d:getInputText()) then
       return self:info(t("До 48 символов, без управляющих символов.","Up to 48 characters, no control characters."))
      end
      if p then p.device_heartbeat_sent={} end
      UI:close(d);v:refresh()
     end}}}}
    UI:show(d);d:onShowKeyboard()
   end})
  if p then nav("device_ids",t("Идентификаторы устройства","Device identifiers"),"device_ids",nil,
   t("Для проверки после переноса настроек","Check after transferring settings")) end
  section(t("АВТОМАТИЧЕСКАЯ СИНХРОНИЗАЦИЯ","AUTO-SYNC"))
  if p then
   toggle("auto",t("Автосинхронизация документов","Auto-sync documents"),p.store.data.settings.auto_sync==true,function(x)
    p.store.data.settings.auto_sync=x;p.store:flush()
   end)
  else note("no_client",t("Deluxe-Sync недоступен","Deluxe-Sync unavailable"),t("Установи и настрой клиент для обмена.","Install and configure the sync client.")) end
  number("interval",t("Периодическая отправка","Periodic push"),r.sync_interval,0,120,1,t(" мин"," min"),function(x) r:setSyncInterval(x) end,
   t("Только при изменении позиции; 0 — выключено.","Only changed positions; 0 disables."),
   r.sync_interval==0 and t("Выкл.","Off") or nil)
  local modes={{key="online",label=t("Только при доступной сети","Only when online")}}
  if r.sync_control:canQuietWifi() then
   modes[#modes+1]={key="temporary",label=t("Тихо включать и выключать","Silently enable and restore")}
   modes[#modes+1]={key="leave_on",label=t("Тихо включать, оставлять включённым","Silently enable and leave on")}
  end
  local quiet=r.sync_control:canQuietWifi()
  choice("wifi_mode",t("Управление Wi-Fi","Wi-Fi behavior"),r.sync_wifi_mode,modes,function(x) r:setSyncWifiMode(x) end,
   not quiet and t("Тихое подключение доступно на Kindle.","Silent connection is available on Kindle.") or nil)
  section(t("ИДЕНТИФИКАЦИЯ КНИГ","BOOK IDENTITY"))
  row("fb2_compat",t("Совместимость FB2 и FB2.ZIP","FB2 / FB2.ZIP compatibility"),{toggle=r.fb2_compat,enabled=r.sync_identity~=nil,
   desc=t("По содержимому FB2; старый ZIP-прогресс доступен при получении.","Use FB2 content; legacy ZIP progress remains available on pull."),
   action=function()
    if r.fb2_compat then if not r:setFB2Compat(false) then self:info(t("Дождись завершения текущего обмена.","Finish the current sync first.")) end;v:refresh()
    elseif r.sync_interval>0 or (p and p.store.data.settings.auto_sync==true) then
     self:info(t("Перед включением отключи автосинхронизацию документов и периодическую отправку. Получи и проверь позицию, затем можешь включить их обратно.","Disable automatic sync and periodic push before enabling. Pull and review first, then re-enable them."))
    else self:confirm(t("На обоих устройствах выбери сопоставление по содержимому. Сначала получи позицию и выбери нужную, затем отправляй. Старые серверные записи не удаляются.","Use content matching on both devices. Pull and review first, then push. Old server records are not deleted."),function() if not r:setFB2Compat(true) then self:info(t("Дождись завершения текущего обмена.","Finish the current sync first.")) end end) end
   end})
  if r.fb2_compat and r.sync_identity then
   local id,old=r.sync_identity:ids()
   if r.sync_identity.error then note("fb2_error",t("Обычный идентификатор ZIP","Native ZIP identity"),t("Архив не подходит для нормализации.","Archive is not eligible for normalization."))
   elseif id and old and id~=old then note("fb2_id",t("FB2-идентификатор","FB2 identity"),id) end
  end
  section(t("РУЧНОЕ УПРАВЛЕНИЕ","MANUAL SYNC"))
  action("push",t("Отправить позицию","Push progress"),function() r.ui:handleEvent(Event:new("DeluxeSyncPushProgress")) end,nil,Sync.available(r.ui,"deluxe_push"))
  action("pull",t("Получить позицию","Pull progress"),function() r.ui:handleEvent(Event:new("DeluxeSyncPullProgress")) end,nil,Sync.available(r.ui,"deluxe_pull"))
  local energy_modes={{key="normal",label=t("Обычный (с уведомлениями)","Normal (with notifications)")}}
  if quiet then energy_modes[#energy_modes+1]={key="quiet",label=t("Тихий (приём: самая дальняя позиция)","Silent (pull: farthest position)")} end
  if r.android_bridge then
   local capability=r.android_bridge.bridgeStatus()
   local authorized=capability and capability.authorized
   if authorized then
    note("android_wifi",t("ReaderX Wi-Fi Bridge подключён","ReaderX Wi-Fi Bridge authorized"),t("Автоматическое управление Wi-Fi разрешено. При отказе Android будет предложена системная панель.","Automatic Wi-Fi control authorized. If Android rejects it, the system panel is offered."))
    energy_modes[#energy_modes+1]={key="quiet",label=t("Тихий (приём: самая дальняя позиция)","Silent (pull: farthest position)")}
   else
    note("android_wifi",t("Wi-Fi на Android","Wi-Fi on Android"),t("Без помощника при запрете прямого переключения открывается системная панель. Обмен продолжится после подключения; выключение потребует ручного переключения.","Without the helper, Android's system panel opens if direct toggling is denied. Sync resumes on connection; turning off requires manual action."))
    action("wifi_bridge",capability and t("Разреши управление в Wi-Fi Bridge","Authorize in Wi-Fi Bridge") or t("Скачать ReaderX Wi-Fi Bridge","Download ReaderX Wi-Fi Bridge"),function()
     if capability then self:info(t("Открой ReaderX Wi-Fi Bridge и включи разрешение для KOReader.","Open ReaderX Wi-Fi Bridge and authorize KOReader."))
     else Device:openLink("https://raw.githubusercontent.com/genrudko/libraryx-plugin/readerx-suite-updates/artifacts/ReaderX-WiFi-Bridge-1.0.apk") end
    end)
   end
   choice("energy_mode",t("Режим энергосберегающей кнопки","Energy sync button mode"),authorized and r.energy_sync_mode or "normal",energy_modes,function(x)r:setEnergySyncMode(x)end)
   if r.sync_control.android_session then action("cancel_energy",t("Отменить ожидающий обмен","Cancel pending exchange"),function() r.sync_control:cancelAndroid();v:refresh() end) end
  else
   choice("energy_mode",t("Режим энергосберегающей кнопки","Energy sync button mode"),r.energy_sync_mode,energy_modes,function(x) r:setEnergySyncMode(x) end)
  end
  action("energy",t("Wi-Fi → отправить → выключить","Wi-Fi → push → off"),function() r:energySync() end,nil,r:canEnergySync())
  action("energy_pull",t("Wi-Fi → получить → выключить","Wi-Fi → pull → off"),function() r:energySync("pull") end,nil,r:canEnergySync())
  if r.sync_bridge and r.sync_bridge.deferred_pull then
   action("pending_pull",t("Подтвердить полученную позицию","Review received position"),function() r.sync_bridge:showDeferredPull();v:refresh() end,
    t("Ожидает ручного выбора.","Awaiting manual review."))
  end

 elseif route=="deluxe" then
  title="Deluxe-Sync"
  local p=Sync.find(r.ui)
  if p then
   local strategies={{key="silent",label=t("Тихо","Silently")},{key="prompt",label=t("Спрашивать","Prompt")},{key="never",label=t("Никогда","Never")}}
   section(t("КОНФЛИКТЫ ПОЗИЦИИ","POSITION CONFLICTS"))
   for _,f in ipairs{{"sync_forward",t("Более новая позиция","Newer position")},{"sync_backward",t("Более старая позиция","Older position")}} do
    local key=f[1]
    choice(key,f[2],p.store.data.settings[key],strategies,function(x) p.store.data.settings[key]=x;p.store:flush() end)
   end
   section(t("СЕРВЕРЫ И ОБСЛУЖИВАНИЕ","SERVERS AND MAINTENANCE"))
   action("servers",t("Серверы","Servers"),function()
    if #p.store:listServers()==0 then p:showServerOnboarding() else p:showServers() end
   end,t("Включено: ","Enabled: ")..#p.store:getEnabledServers())
   action("queue",t("Очередь отправки","Queued updates"),function() p:showQueuedUpdates() end,t("Записей: ","Items: ")..(p.queue and p.queue:count() or 0),p.queue~=nil)
   action("deluxe_more",t("Дополнительные настройки Deluxe-Sync","More Deluxe-Sync settings"),function()
    -- This external plugin owns its own settings and account dialogs.
    local menu={};p:addToMainMenu(menu)
    local entry=menu.progress_sync_deluxe
    if entry then
     if #p.store:listServers()==0 then p:showServerOnboarding()
     else
      local items=entry.sub_item_table_func and entry.sub_item_table_func() or entry.sub_item_table
      v:push("external",{title="Deluxe-Sync",items=items or {}})
     end
    end
   end)
  end
 elseif route=="external" then
  title=a.title
  for i,item in ipairs(a.items or {}) do
   local label=item.text_func and item.text_func() or item.text or ""
   local enabled=item.enabled~=false and (not item.enabled_func or item.enabled_func())
   local checked
   if item.checked_func then checked=item.checked_func() elseif item.checked~=nil then checked=item.checked end
   row("external:"..i,label,{enabled=enabled,toggle=checked,arrow=item.sub_item_table~=nil,
    action=function()
     local sub=item.sub_item_table_func and item.sub_item_table_func() or item.sub_item_table
     if sub and #sub>0 then v:push("external",{title=label,items=sub})
     elseif item.callback then item.callback();v:refresh() end
    end})
  end
 elseif route=="device_ids" then
  title=t("Идентификаторы устройства","Device identifiers")
  local p=Sync.find(r.ui)
  note("native_device_id","KOReader",tostring(G_reader_settings:readSetting("device_id") or "—"))
  note("deluxe_device_id","Deluxe-Sync",tostring(p and p.store.data.device_id or "—"))
  note("id_hint",t("Проверка после клонирования","Check after cloning"),t("Сравни идентификаторы на двух читалках: они должны различаться. Имя устройства не меняет идентификаторы и не удаляет серверные записи.","Compare identifiers on both readers: they should differ. Renaming does not change identifiers or delete server records."))
  local function canSplit()
   return p and p.queue and p.queue:count()==0 and p.store.data.settings.auto_sync~=true and r.sync_interval==0
    and not p.auto_pull_in_flight and not p.preview and not (r.sync_bridge and r.sync_bridge:isBusy())
  end
  action("split_deluxe_id",t("Создать новый ID Deluxe-Sync","Create new Deluxe-Sync ID"),function()
   if not canSplit() then return self:info(t("Отключи автообмен и периодическую отправку, дождись окончания обмена и освободи очередь.","Disable auto-sync and periodic push, finish sync and empty the queue first.")) end
   self:confirm(t("Только если у двух читалок одинаковый ID Deluxe-Sync. Сервер увидит эту читалку как новое устройство; старые записи не удаляются, статистика может разделиться. ID самого KOReader не меняется. Продолжить?","Only if both readers share a Deluxe-Sync ID. The server will see this reader as a new device; old records remain, statistics may split. KOReader's own ID is unchanged. Continue?"),function()
    if not canSplit() then return self:info(t("Обмен начался, повтори после завершения.","Sync started; retry after completion.")) end
    local identity=require("readerxdevice")
    local good,ok=pcall(identity.replaceDeluxeId,p.store,function(id)
     return require("readerxrestoreidentity").read(p.store.settings_obj.file).data.device_id==id
    end)
    if not good or not ok then return self:info(t("Не удалось сохранить новый ID. Проверь накопитель.","Could not save new ID. Check storage.")) end
    p.device_heartbeat_sent={}
    self:info(t("Новый ID сохранён. Следующая отправка создаст отдельную запись устройства.","New ID saved. The next push creates a separate device record."))
   end,t("Создать новый ID","Create new ID"))
  end,t("Только для ранее клонированных устройств; имя и сервер остаются прежними.","Only for previously cloned devices; name and server stay unchanged."),p~=nil)

 elseif route=="sync_status" then
  title=t("Состояние синхронизации","Sync status")
  local state=r.sync_control:status() or (r.sync_bridge and r.sync_bridge:state()) or "idle"
  local states={
   {"sent","✓",t("Позиция отправлена всем серверам","Position sent to all servers")},
   {"dirty","↑",t("Локальная позиция изменилась","Local position changed")},
   {"received","↓",t("Получена позиция; не обязательно принята","Remote position fetched, not necessarily accepted")},
   {"busy","↻",t("Выполняется обмен","Sync in progress")},
   {"queued","◷",t("Ожидает отправки","Queued")},
   {"error","!",t("Ошибка","Error")},
   {"mixed","◐",t("Разные результаты серверов","Mixed server results")},
   {"empty","⇣",t("Сервер не вернул позицию","Empty server response")},
   {"idle","⊘",t("Нет результата в этом сеансе","No known result this session")},
  }
  for _,st in ipairs(states) do if st[1]==state then note("status",t("Текущий статус","Current status"),st[2].."  "..st[3]) end end
  if r.sync_bridge and r.sync_bridge.last_quiet_pull then
   local quiet={applied=t("Переход на дальнюю позицию выполнен","Moved to farthest position"),not_ahead=t("Текущая позиция не ближе серверной; оставлена","Local position is at least as far; kept"),no_remote=t("Нет полученных позиций","No remote positions"),no_valid_position=t("Нет корректной позиции","No valid position"),not_applied=t("Переход не подтверждён","Navigation not confirmed"),unavailable=t("Чтение недоступно","Reading unavailable")}
   note("quiet_pull_result",t("Тихий приём","Silent pull"),quiet[r.sync_bridge.last_quiet_pull] or "—")
  end
  local p=Sync.find(r.ui)
  local j=r.sync_journal
  local function pct(n) return type(n)=="number" and string.format("%.1f%%",n*100) or "—" end
  local function stamp(n) return type(n)=="number" and os.date("%Y-%m-%d %H:%M",n) or "—" end
  local history=j and j:history() or {}
  note("sync_device",t("Устройство","Device"),require("readerxdevice").get(G_reader_settings,Device.model))
  if p then
   local _,local_pct=p:getCurrentProgress()
   note("local_progress",t("Локальная позиция","Local position"),pct(local_pct))
   local queued=0
   for _,q in ipairs(p.queue and p.queue:list() or {}) do
    local srv=p.store:getServer(q.server_id)
    if srv and r.sync_bridge and r.sync_bridge:matches(srv,q.document) then queued=queued+1 end
   end
   note("queued_count",t("Очередь текущей книги / всего","Book queue / total"),queued.." / "..tostring(p.queue and p.queue:count() or 0))
   note("next_period",t("Следующая проверка таймера","Next periodic check"),stamp(r.sync_control.next_due))
   local last_push,last_pull,last_applied
   for _,e in ipairs(history) do
    if e.state=="sent" and not last_push then last_push=e end
    if e.state=="received" and not last_pull then last_pull=e end
    if e.state=="applied" and not last_applied then last_applied=e end
   end
   note("last_push",t("Последняя подтверждённая отправка","Last acknowledged push"),last_push and (stamp(last_push.ts).." · "..pct(last_push.percent).." · "..last_push.server) or "—")
   note("last_pull",t("Последнее получение","Last fetch"),last_pull and (stamp(last_pull.ts).." · "..pct(last_pull.percent).." · "..last_pull.server) or "—")
   note("last_apply",t("Последнее применение","Last apply"),last_applied and (stamp(last_applied.ts).." · "..pct(last_applied.percent)) or "—")
   nav("sync_history",t("История обмена этой книги","Book sync history"),"sync_history")
   nav("sync_rollback",t("Возврат к позиции до обмена","Restore pre-sync position"),"sync_rollback",nil,nil,j~=nil and #j:checkpoints()>0)
   if j and j.storage_error then note("journal_error",t("Журнал: запись не подтверждена","Journal: persistence not confirmed")) end
   section(t("ВОЗМОЖНОСТИ СЕРВЕРОВ","SERVER CAPABILITIES"))
   for i,srv in ipairs(p.store:getEnabledServers()) do
    local caps={}
    for _,f in ipairs{{"serverSupportsAnnotations",t("Аннотации","Annotations")},{"serverSupportsBookFeedback",t("Оценки","Ratings")},{"serverSupportsReadingStatistics",t("Статистика (отправка)","Statistics (upload)")},{"serverSupportsVocabulary",t("Словарь","Vocabulary")}} do
     local good,value=pcall(function()return p[f[1]] and p[f[1]](p,srv)end)
     if good and value then caps[#caps+1]=f[2] end
    end
    local server=srv
    action("sync_server_"..i,tostring(srv.name or ("#"..i)),function()p:showServer(server)end,#caps>0 and table.concat(caps,", ") or t("Дополнительные возможности не подтверждены","Enhanced capabilities not confirmed"))
   end
  end
  action("refresh",t("Обновить статус","Refresh status"),function() v:refresh() end)
  section(t("ОБОЗНАЧЕНИЯ","LEGEND"))
  for _,st in ipairs(states) do note(st[1],st[2].."  "..st[3]) end
  note("hint",t("Статус отправки не подтверждает получение другим устройством.","Sent status does not confirm delivery to another device."))
 elseif route=="sync_history" or route=="sync_rollback" then
  local j=r.sync_journal
  if route=="sync_history" then
   title=t("История обмена","Sync history")
   local states={sent=t("Отправлено","Sent"),received=t("Получено","Fetched"),empty=t("Нет позиции","Empty"),error=t("Ошибка","Error"),applied=t("Позиция применена","Applied"),restored=t("Локальный возврат","Restored locally")}
   for i,e in ipairs(j and j:history() or {}) do
    note("history_"..i,states[e.state] or e.state,os.date("%Y-%m-%d %H:%M",e.ts)..(e.percent and (" · "..string.format("%.1f%%",e.percent*100)) or "")..(e.server~="" and (" · "..e.server) or "")..(e.http and (" · HTTP "..e.http) or ""))
   end
   if #rows==0 then note("history_empty",t("Нет записей","No entries")) end
  else
   title=t("Возврат к позиции","Restore position")
   for i,e in ipairs(j and j:checkpoints() or {}) do
    local checkpoint=e
    action("checkpoint_"..i,os.date("%Y-%m-%d %H:%M",e.ts)..(e.percent and (" · "..string.format("%.1f%%",e.percent*100)) or ""),function()
     if r.sync_bridge and r.sync_bridge:isBusy() then return self:info(t("Дождись завершения обмена.","Finish synchronization first.")) end
     self:confirm(t("Вернуть локальную позицию? Эта команда ничего не отправляет на сервер. Последующая автосинхронизация может отправить новую позицию.","Restore local position? This command sends nothing to the server. Later auto-sync may send the new position."),function()
      if not j:restore(checkpoint.id,function(ok)self:info(ok and t("Позиция восстановлена","Position restored") or t("Точное восстановление не подтверждено","Exact restore not confirmed"));v:refresh()end) then
       self:info(t("Позиция недоступна или книга изменилась.","Position unavailable or book changed."))
      end
     end)
    end,e.location.kind=="page" and t("Страница (без масштаба PDF)","Page (not PDF zoom)") or t("Точная позиция текста","Exact text position"))
   end
   if #rows==0 then note("no_checkpoints",t("Нет доступных позиций","No available checkpoints")) end
  end
 elseif route=="reading_modes" or route=="reading_mode_new" or route=="reading_mode_detail" then
  local M=require("readerxmodes")
  local all=M.load(r)
  local function apply(p)
   self:confirm(t("Применить режим? Оформление книги и выбранные параметры будут изменены. Предыдущий режим можно восстановить.","Apply mode? The book appearance and selected settings will change. You can restore the previous mode."),function()
    local ok=M.apply(r,p)
    if not ok then self:info(t("Не удалось применить режим. Заверши синхронизацию и сохрани изменения оформления.","Could not apply mode. Finish syncing and save the style draft.")) end
   end)
  end
  if route=="reading_modes" then
   title=t("Режимы чтения","Reading modes")
   section(t("ПРЕДУСТАНОВЛЕННЫЕ","PRESETS"))
   for _,p in ipairs{{"normal",t("Обычное чтение","Normal")},{"night",t("Ночное чтение","Night")},{"onehand",t("Одной рукой","One-handed")},{"energy",t("Экономия заряда","Battery saving")},{"immersive",t("Погружение","Immersive")}} do
    local id=p[1]
    local hints={normal=t("Обычные колонтитулы, дневной режим","Original bars, day mode"),night=t("Ночной режим, мягкая подсветка, без верхней строки","Night mode, low light, no header"),onehand=t("Меняет зоны касания","Changes tap zones"),energy=t("Без периодической отправки, тихий обмен","No periodic push, silent sync"),immersive=t("Скрывает обе строки и линейку","Hides both bars and ruler")}
    action("mode_"..id,p[2],function()apply(M.preset(id,r))end,hints[id])
   end
   section(t("МОИ РЕЖИМЫ","MY MODES"))
   for i,p in ipairs(all) do nav("mode_custom_"..i,p.name,"reading_mode_detail",{index=i}) end
   nav("mode_new",t("Сохранить текущие настройки","Save current settings"),"reading_mode_new",{groups={layout=true,typography=true,controls=true,energy=false,display=false}})
   action("mode_undo",t("Вернуть предыдущий режим","Restore previous mode"),function()if not M.undo(r) then self:info(t("Нет доступного режима или сейчас нельзя применить.","No saved mode or currently unavailable."))end;v:refresh()end,nil,G_reader_settings:readSetting("readerx_mode_previous_v1")~=nil)
   section(t("ПЕРЕНОС ПРОФИЛЕЙ","TRANSFER"))
   action("mode_export",t("Экспорт режимов","Export modes"),function()
    self:confirm(t("Записать файл профилей? Сетевые и аппаратные настройки не экспортируются.","Write profile file? Network and hardware settings are not exported."),function()
     local ok,path=M.export(r);self:info(ok and path or t("Ошибка записи","Write error"))
    end)
   end,M.exportPath())
   action("mode_import",t("Импорт режимов","Import modes"),function()local ok,n=M.import(r);self:info(ok and (t("Добавлено: ","Added: ")..n) or t("Не удалось прочитать файл","Could not read file"));v:refresh()end,M.exportPath())
  elseif route=="reading_mode_new" then
   title=t("Новый режим","New mode")
   local groups=a.groups
   for _,f in ipairs{{"layout",t("Колонтитулы и интерфейс","Bars and layout")},{"typography",t("Типографика и оформление книги","Typography and book style")},{"controls",t("Зоны и быстрая панель","Tap zones and quick panel")},{"energy",t("Энергетические настройки (локально)","Energy settings (local)")},{"display",t("Подсветка и ночной режим (локально)","Light and night mode (local)")}} do
    local key=f[1];toggle("mode_scope_"..key,f[2],groups[key],function(x)groups[key]=x end)
   end
   action("mode_save",t("Сохранить под именем","Save named mode"),function()
    if r.styles and r.styles.preview_active then return self:info(t("Сначала сохрани или отмени черновик оформления.","Save or discard the style draft first.")) end
    local d;d=require("ui/widget/inputdialog"):new{title=t("Название режима","Mode name"),input="",allow_newline=false,
     buttons={{{text=t("Отмена","Cancel"),callback=function()UI:close(d)end},{text=t("Сохранить","Save"),is_enter_default=true,callback=function()
      if M.save(r,d:getInputText(),M.capture(r,groups)) then UI:close(d);v:back() else self:info(t("Проверь название, дубликаты и лимит 24 режима.","Check name, duplicates and 24-mode limit."))end
     end}}}}
    UI:show(d);d:onShowKeyboard()
   end)
  else
   local p=all[a.index]
   title=p and p.name or t("Режим удалён","Mode removed")
   if p then
    action("mode_apply",t("Применить","Apply"),function()apply(p.profile)end)
    action("mode_delete",t("Удалить","Delete"),function()self:confirm(t("Удалить режим?","Delete mode?"),function()M.remove(r,a.index);v:back()end)end)
   end
  end
 elseif route=="profiles" and s then
  title=t("Профили оформления","Style profiles")
  if self:styleReady() then
   section(t("ОФОРМЛЕНИЕ","STYLES"))
   note("profile_status",self:styleStatus())
   for _,f in ipairs{{"classic",t("Классический профиль","Classic preset")},{"compact",t("Компактный профиль","Compact preset")}} do
    local key=f[1]
    action(key,f[2],function() s:_update(s.styles.copy(s.styles.PRESETS[key]));v:refresh() end,t("Загрузить для предпросмотра","Load as preview"))
   end
   nav("style_apply",t("Применение и предпросмотр","Apply and preview"),"style_apply")
   action("named_save",t("Сохранить под именем","Save named profile"),function() self:saveNamed(v) end,nil,s.named_profiles~=nil)
  end
  nav("named",t("Именованные профили","Named profiles"),"named",nil,nil,s.named_profiles~=nil,s.named_profiles and tostring(#s.named_profiles.profiles) or nil)
  section(t("АРХИВЫ","ARCHIVES"))
  action("export",t("Создать архив оформления","Export style archive"),function() dofile(s.path.."/portable_ui.lua").export(s);v:refresh() end)
  nav("archives",t("Восстановить из архива","Restore from archive"),"archives")
  nav("full_backup",t("Полный бэкап KOReader","Full KOReader backup"),"full_backup",nil,t("Также в разделе «Обслуживание»","Also in Maintenance"))
  if self:styleReady() then
   section(t("СБРОС","RESET"))
   action("reset_book",t("Сбросить профиль книги","Reset book style"),function()
    self:confirm(t("Удалить особое оформление текущей книги?","Remove the current book style override?"),function() s:_reset_book() end)
   end)
   action("reset_all",t("Сбросить общий профиль и книгу","Reset global and book style"),function()
    self:confirm(t("Удалить общий профиль и профиль этой книги? Именованные профили останутся.","Remove global and current book styles? Named profiles remain."),function() s:_clear_global_and_book() end)
   end)
  end
 elseif route=="maintenance" then
  title=t("Обслуживание","Maintenance")
  nav("updates",t("Обновление ReaderX Suite","ReaderX Suite update"),"updates",nil,t("Версия, проверка и установка","Version, check and install"))
  nav("cloud_backups",t("Облачные бэкапы","Cloud backups"),"cloud_backups",nil,t("Компактные и полные, шифрование, восстановление","Compact and full, encryption, restore"))
  nav("compact_settings",t("Компактные копии настроек","Compact settings backups"),"compact_settings",nil,t("Копия перед обновлением, интервал, восстановление","Pre-update backup, interval, restore"))
  nav("full_backup",t("Полный бэкап KOReader","Full KOReader backup"),"full_backup",nil,t("Настройки, шрифты, плагины и данные чтения","Settings, fonts, plugins and reading data"))
  nav("diagnostics",t("Диагностика","Diagnostics"),"diagnostics",nil,t("Проверка компонентов и локальный отчёт","Component check and local report"))
  nav("about",t("О ReaderX Suite","About ReaderX Suite"),"about")
 elseif route:match("^cloud_") then
  title=require("readerxcloudui").page(self,frame,v,{note=note,nav=nav,action=action,section=section,toggle=toggle})
 elseif route=="compact_settings" then
  title=t("Компактные копии настроек","Compact settings backups")
  local M=require("readerxmaintenance");local o=M.options()
  note("compact_scope",t("Только настройки","Settings only"),t("Без книг, индекса, шрифтов, кода и очереди. Локальные архивы не зашифрованы и могут содержать пароли.","No books, index, fonts, code or queue. Local archives are unencrypted and may contain passwords."))
  toggle("before_update",t("Копия перед обновлением","Backup before update"),o.before,function(x)M.set("before",x)end)
  choice("compact_interval",t("Интервал копирования","Backup interval"),o.days,{
   {key=0,label=t("Отключено","Off")},{key=1,label=t("Каждый день","Daily")},{key=7,label=t("Раз в неделю","Weekly")},{key=30,label=t("Раз в месяц","Monthly")}},
   function(n)if n==0 then M.set("days",0)else self:confirm(t("Автоматически сохранять локальные незашифрованные настройки при чтении, без пробуждения устройства?","Automatically save local unencrypted settings while reading, without waking the device?"),function()M.set("days",n)end)end end)
  local keep={}
  for n=1,10 do keep[#keep+1]={key=n,label=tostring(n)} end
  choice("compact_retention",t("Хранить последних копий","Keep recent backups"),o.keep,keep,function(n)M.set("keep",n)end)
  note("compact_last",t("Последняя копия","Last backup"),o.last>0 and os.date("%Y-%m-%d %H:%M",o.last) or "—")
  action("compact_create",t("Создать копию сейчас","Create backup now"),function()self:confirm(t("Создать локальный незашифрованный архив настроек?","Create local unencrypted settings archive?"),function()
   local called,ok,path=require("readerxprogress").run(self,function(progress)return M.create(r,progress)end)
   if not called then path=ok;ok=false end
   self:info(ok and path or t("Не удалось создать копию: ","Backup failed: ")..tostring(path));v:refresh()
  end)end)
  nav("compact_backups",t("Восстановить компактную копию","Restore compact backup"),"compact_backups")
  nav("cloud_backups",t("Облачные бэкапы","Cloud backups"),"cloud_backups")
 elseif route=="diagnostics" then
  title=t("Диагностика","Diagnostics")
  local M=require("readerxmaintenance")
  action("diag_show",t("Проверить компоненты","Check components"),function()
   local d=M.diagnostic(r);local rows={};for k,value in pairs(d) do rows[#rows+1]=k..": "..tostring(value) end;table.sort(rows);self:info(table.concat(rows,"\n"))
  end)
  action("diag_export",t("Сохранить диагностический отчёт","Save diagnostic report"),function()local ok,path=pcall(M.export,r);self:info(ok and path or t("Не удалось записать отчёт","Report write failed"))end,t("Без имён устройств, книг, адресов и токенов. Ничего не отправляется в сеть.","No device names, books, addresses or tokens. Nothing is uploaded."))
 elseif route=="compact_backups" then
  title=t("Компактные копии","Compact backups")
  local B=require("readerxbackup");local ok,names=pcall(function()return B.listCompact(B.roots(r.ui.libraryx))end)
  if not ok then note("error",t("Ошибка доступа","Access error")) else
   if #names==0 then note("empty",t("Нет копий","No backups")) end
   for i,name in ipairs(names) do nav("compact:"..i,name,"full_restore",{name=name,compact=true}) end
  end
 elseif route=="full_backup" then
  title=t("Полный бэкап KOReader","Full KOReader backup")
  local B=require("readerxbackup")
  local roots=B.roots(r.ui.libraryx)
  note("backup_scope",t("Локальная резервная копия","Local backup"),t("ZIP: настройки, шрифты, профили, LibraryX, ReaderX и Deluxe-Sync. Боковые файлы .sdr в папке LibraryX входят; сами книги и .sdr вне неё — нет.","ZIP: settings, fonts, profiles, LibraryX, ReaderX and Deluxe-Sync. Sidecars inside the LibraryX folder are included; books and sidecars outside it are excluded."))
  action("create_full",t("Создать полный бэкап","Create full backup"),function()
   self:confirm(t("Архив не зашифрован и может содержать пароли и токены. Храни его локально. Создать?","The archive is not encrypted and may contain passwords and tokens. Keep it private. Create?"),function()
    local ok,path,n,size=require("readerxprogress").run(self,function(progress)
     r.ui:saveSettings()
     return B.create(roots,false,progress)
    end)
    if ok then self:info(t("Бэкап создан и проверен: ","Backup created and verified: ")..path.."\n"..n..t(" файлов"," files").." · "..string.format("%.1f MiB",size/1048576))
    else self:info(t("Ошибка бэкапа: ","Backup failed: ")..tostring(path)) end
   end)
  end)
  nav("full_backups",t("Восстановить полный бэкап","Restore full backup"),"full_backups")
  nav("cloud_backups",t("Облачные бэкапы","Cloud backups"),"cloud_backups")
  local ok,folder=pcall(B.folder,roots)
  note("backup_folder",t("Папка архивов","Backup folder"),tostring(folder))
  action("restore_report",t("Результат последнего восстановления","Last restore result"),function()
   local f=io.open(B.folder(roots).."/last-restore.txt","r")
   if f then local s=f:read(4096);f:close();self:info(s or "") else self:info(t("Нет отчёта.","No report.")) end
  end)
 elseif route=="full_backups" then
  title=t("Полные бэкапы","Full backups")
  local B=require("readerxbackup");local roots=B.roots(r.ui.libraryx)
  local ok,names=pcall(B.list,roots)
  if not ok then note("error",t("Ошибка доступа","Access error"),tostring(names))
  else
   if #names==0 then note("empty",t("Нет архивов","No backups")) end
   for i,name in ipairs(names) do nav("full:"..i,name,"full_restore",{name=name}) end
  end
 elseif route=="full_restore" then
  title=t("Восстановление","Restore")
  local B=require("readerxbackup");local roots=B.roots(r.ui.libraryx)
  note("archive",a.name)
  if a.compact then note("restore_warn",t("Только доверенные архивы","Trusted archives only"),t("Будут заменены только файлы настроек из копии. Книги, плагины и очередь не заменяются. Создаётся страховочная копия.","Only archived settings files will be replaced. Books, plugins and queue remain. A safety copy is created.")) else note("restore_warn",t("Только доверенные архивы","Trusted archives only"),t("Файлы настроек и плагинов будут заменены после выхода. Лишние файлы не удаляются. Сначала создаётся страховочный бэкап.","Settings and plugin files will be replaced after exit. Extra files remain. A safety backup is created first.")) end
  local function restore(portable)
   if r.styles and r.styles.preview_active then return self:info(t("Сначала сохрани или отмени изменения оформления.","Save or discard style changes first.")) end
   if r.sync_bridge and r.sync_bridge:isBusy() then return self:info(t("Дождись завершения синхронизации.","Finish synchronization first.")) end
   local msg=portable and t("Перенести настройки? Имя и идентификаторы этой читалки сохраняются. Очередь отправки и код плагинов из архива не переносятся. Используй только свой доверенный бэкап.","Transfer settings? This reader keeps its name and identifiers. The archived outgoing queue and plugin code are not transferred. Use only your trusted backup.") or
    t("Восстановить архив вместе с идентификаторами и очередью? Только для восстановления этой же читалки. Используй только свой доверенный бэкап.","Restore the archive including identifiers and queue? Only for recovery of this same reader. Use only your trusted backup.")
   if a.compact and not portable then msg=t("Восстановить настройки этой же читалки? Идентификаторы будут взяты из архива, очередь и код останутся. Используй только свой доверенный бэкап.","Restore settings of this same reader? IDs come from the archive; queue and code remain. Use only your trusted backup.") end
   self:confirm(msg,function()
    local ok,plan=require("readerxprogress").run(self,function(progress)return B.prepare(roots,a.name,portable,progress)end,t("Подготовка восстановления","Preparing restore"))
    if not ok then return self:info(t("Архив не восстановлен: ","Restore failed: ")..tostring(plan)) end
    if r.ui.saveSettings then r.ui:saveSettings() else UI:broadcastEvent(Event:new("FlushSettings"));G_reader_settings:flush() end
    B.schedule(plan)
    self:forceClose()
    UI:nextTick(function()
     if Device:canRestart() then UI:broadcastEvent(Event:new("Restart"))
     else UI:broadcastEvent(Event:new("Exit",function() UI:quit(0) end)) end
    end)
   end,t("Восстановить","Restore"))
  end
  action("transfer_full",t("Перенести с другой читалки","Transfer from another reader"),function() restore(true) end,
   t("Сохранить своё имя, идентификаторы, очередь и версию плагинов","Keep this reader's name, identifiers, queue and plugin version"))
  action("restore_full",t("Восстановить эту читалку","Restore this reader"),function() restore(false) end,
   t("Полное восстановление, включая идентичность архива","Exact recovery including the archived identity"))
 elseif route=="named" and s then
  title=t("Именованные профили","Named profiles")
  local names=s.named_profiles and s.named_library.names(s.named_profiles) or {}
  if #names==0 then note("empty",t("Нет сохранённых профилей","No saved profiles")) end
  for i,name in ipairs(names) do nav("named:"..i,name,"named_profile",{name=name}) end
  if self:styleReady() then action("save_named",t("+ Сохранить новый профиль","+ Save new profile"),function() self:saveNamed(v) end,nil,s.named_profiles~=nil) end
 elseif route=="named_profile" and s then
  title=a.name
  local original=s.named_profiles and s.named_library.find(s.named_profiles,a.name)
  if original then
   if self:styleReady() then
    action("preview_named",t("Загрузить для предпросмотра","Load as preview"),function()
     if not s.named_ui.available_fonts(original) then return self:info(t("В профиле есть отсутствующий шрифт.","A required font is not installed.")) end
     if s:_update(original) then v:push("style_apply") end
    end)
    action("overwrite_named",t("Перезаписать текущим оформлением","Overwrite with current style"),function()
     self:confirm(t("Перезаписать профиль «","Overwrite profile “")..a.name..t("»?","”?"),function()
      if not equal(original,s.named_library.find(s.named_profiles,a.name)) then return self:info(t("Профиль изменился. Повтори выбор.","Profile changed. Retry.")) end
      if not s.named_ui.save(s,a.name,s.draft,true) then self:info(t("Сохранение не подтверждено.","Save not verified.")) end
     end)
    end)
   end
   action("delete_named",t("Удалить профиль","Delete profile"),function()
    self:confirm(t("Удалить именованный профиль? Текущее оформление не изменится.","Delete the named profile? Active style is unchanged."),function()
     if not equal(original,s.named_library.find(s.named_profiles,a.name)) then return self:info(t("Профиль изменился.","Profile changed.")) end
     if s.named_ui.delete(s,a.name) then v:back() else self:info(t("Удаление не подтверждено.","Deletion not verified.")) end
    end,t("Удалить","Delete"))
   end)
  else note("missing",t("Профиль не найден","Profile not found")) end
 elseif route=="archives" and s then
  title=t("Архивы оформления","Style archives")
  local p=dofile(s.path.."/portable_ui.lua")
  local names=p.listArchives()
  if #names==0 then note("empty",t("Нет архивов CRPREF1","No CRPREF1 archives")) end
  for i,name in ipairs(names) do nav("archive:"..i,name,"archive",{name=name}) end
 elseif route=="archive" and s then
  title=t("Архив оформления","Style archive")
  local p=dofile(s.path.."/portable_ui.lua");local archive=p.readArchive(a.name)
  note("filename",a.name)
  if archive then
   action("import_named",t("Импортировать именованные профили","Import named profiles"),function() p.import_named(s,a.name,archive) end)
   action("import_style",t("Предпросмотр общего оформления","Preview global style"),function()
    if p.preview_global(s,archive.global_style) then v:push("style_apply") end
   end,nil,self:styleReady() and archive.global_style~=nil)
   action("import_zones",t("Восстановить назначения зон 3 × 3","Restore 3 × 3 tap assignments"),function() p.import_zones(s,archive.tap_grid,a.name,archive) end,nil,archive.tap_grid~=nil)
  else note("invalid",t("Архив повреждён или недоступен","Archive missing or invalid")) end
 elseif route=="updates" then
  title=t("Обновление ReaderX Suite","ReaderX Suite update")
  local U=require("readerxupdater")
  note("installed",t("Установленная версия","Installed version"),U.VERSION)
  local ok,paths=pcall(U.paths,r.path)
  if not ok then note("update_error",t("Комплект недоступен","Suite unavailable"),tostring(paths))
  else
   local function ready()
    if s and s.preview_active then self:info(t("Сначала сохрани или отмени оформление.","Save or discard style changes first."));return false end
    if r.sync_bridge and r.sync_bridge:isBusy() then self:info(t("Дождись завершения синхронизации.","Finish synchronization first."));return false end
    return true
   end
   local function restart(plan)
    r.ui:saveSettings()
    local M=require("readerxmaintenance")
    if M.options().before then
     local called,good,why=require("readerxprogress").run(self,function(progress)return M.create(r,progress)end)
     if not called then why=good;good=false end
     if not good then if plan.tx then U.discard(plan) end;error(t("Обновление отменено: не создан бэкап настроек. ","Update cancelled: settings backup failed. ")..tostring(why)) end
    end
    U.schedule(plan);self:forceClose()
    UI:nextTick(function()
     if Device:canRestart() then UI:broadcastEvent(Event:new("Restart"))
     else UI:broadcastEvent(Event:new("Exit",function() UI:quit(0) end)) end
    end)
   end
   local selected=U.channel()
   choice("update_channel",t("Источник обновлений","Update source"),selected,{
    {key="auto",label=t("Автоматически (GitHub → VPS)","Automatic (GitHub → VPS)")},
    {key="github",label="GitHub"},
    {key="vps",label="VigilaNTe (VPS)"}
   },function(value)
    U.setChannel(value);self.suite_release=nil;self.suite_source=nil
   end)
   action("check_update",t("Проверить обновления","Check for updates"),function()
    -- A generic WAN/DNS probe must not block a reachable alternate feed.
    require("ui/network/manager"):runWhenConnected(function()
     if r.closed then return end
     self.suite_release=nil;self.suite_source=nil
     local good,m,source=require("readerxprogress").run(self,function(progress)
      return U.check(nil,selected,progress)
     end,t("Проверка обновлений","Checking updates"))
     if good then
      self.suite_release=m;self.suite_source=source
      if not U.newer(m.version,U.VERSION) then
       self:info(t("На выбранном источнике нет более новой версии.","No newer version on the selected source."))
      end
     else self:info(t("Ошибка обновления: ","Update failed: ")..tostring(m))end
     self:refresh()
    end)
   end)
   if self.suite_release then
    local m=self.suite_release
    note("available",t("Доступная версия","Available version"),m.version.." · "..U.channelLabel(self.suite_source)..(m.notes and "\n"..m.notes or ""))
    action("install_update",t("Скачать и установить","Download and install"),function()
     if not ready() then return end
     self:confirm(t("Обновить все три плагина и перезапустить KOReader? Настройки и книги не заменяются. Предыдущий комплект сохранится для отката.","Update all three plugins and restart KOReader? Settings and books are untouched. The previous suite is retained for rollback."),function()
      require("ui/network/manager"):runWhenConnected(function()
       if r.closed then return end
       local good,plan=require("readerxprogress").run(self,function(progress)return U.prepare(paths,m,nil,progress,selected,self.suite_source)end,t("Обновление ReaderX Suite","ReaderX Suite update"))
       if good then good,plan=pcall(restart,plan)end
       if not good then self:info(t("Ошибка обновления: ","Update failed: ")..tostring(plan))end
       if not r.closed then self:refresh()end
      end)
     end)
    end,string.format("%.0f KiB",m.size/1024),U.newer(m.version,U.VERSION))
   end
   action("rollback_update",t("Вернуть предыдущую версию","Restore previous version"),function()
    if ready() then self:confirm(t("Вернуть предыдущие файлы плагинов и перезапустить? Настройки не откатываются.","Restore previous plugin files and restart? Settings are not rolled back."),function() restart(U.rollbackPlan(paths)) end) end
   end,nil,U.hasRollback(paths))
   local report=U.report(paths)
   if report then note("last_update",t("Последнее обновление","Last update"),report) end
   note("channel",t("Канал ReaderX Suite","ReaderX Suite channel"),t("Единый комплект: GitHub и зеркало VigilaNTe. SHA-256 проверяется всегда. Установка только после подтверждения.","Unified suite: GitHub and VigilaNTe mirror. SHA-256 is always verified. Installs only after confirmation."))
  end
 elseif route=="about" then
  title=t("О ReaderX","About ReaderX")
  note("version","ReaderX 1.1.5",t("Единый центр настроек для KOReader.","Unified settings center for KOReader."))
  note("native",t("Независимый плагин","Independent plugin"),t("Не изменяет исходные файлы KOReader. LibraryX и Deluxe-Sync работают отдельно.","Does not modify KOReader source files. LibraryX and Deluxe-Sync remain independent."))
  note("help",t("Управление","Navigation"),t("Назад — один уровень. × — выход. Свайп и стрелки внизу — страницы. Удержание пункта — полная подпись.","Back goes one level. × exits. Swipe or footer arrows change pages. Hold a row for its full label."))
 else
  title=t("Настройки","Settings")
  note("unavailable",t("Раздел недоступен","Section unavailable"))
 end
 return {title=title,rows=rows}
end
return C
