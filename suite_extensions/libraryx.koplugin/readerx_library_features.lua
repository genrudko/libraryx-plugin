-- Indexed shelves, conservative series order, native OPDS integration.
local M={KEY="readerx_library_shelves_v1"}
local Meta=require("libraryxmetadata")
local Filters=require("libraryxfilters")
local builtin={"continue","next_series","to_read","recent","finished"}
local built={}
for _,x in ipairs(builtin) do built[x]=true end
local function tr(a,b)
 local lang=G_reader_settings:readSetting("libraryx_language","system")
 if lang~="ru" and lang~="en" then lang=G_reader_settings:readSetting("language","en") end
 return tostring(lang):lower():sub(1,2)=="ru" and a or b
end
local function text(x,limit)
 if type(x)~="string" or #x>limit or x:find("[%z%c]") then return nil end
 x=x:match("^%s*(.-)%s*$");return x~="" and x or nil
end
function M.normalize(raw)
 raw=type(raw)=="table" and raw or {}
 local c={version=1,home=raw.home==true,offer_next=raw.offer_next==true,opds_root=raw.opds_root==true,order={},hidden={},saved={}}
 local seen={}
 for _,id in ipairs(type(raw.order)=="table" and raw.order or {}) do
  if built[id] and not seen[id] then c.order[#c.order+1]=id;seen[id]=true end
 end
 for _,id in ipairs(builtin) do if not seen[id] then c.order[#c.order+1]=id end end
 for _,id in ipairs(builtin) do c.hidden[id]=type(raw.hidden)=="table" and raw.hidden[id]==true or false end
 local names={}
 for _,s in ipairs(type(raw.saved)=="table" and raw.saved or {}) do
  if #c.saved>=20 then break end
  if type(s)=="table" then
   local name=text(s.name,192)
   if name and not names[name] then
    c.saved[#c.saved+1]={name=name,filters=Filters.normalize(s.filters),query=text(s.query,256),unread=s.unread==true};names[name]=true
   end
  end
 end
 return c
end
function M.load() return M.normalize(G_reader_settings:readSetting(M.KEY)) end
function M.save(c)
 G_reader_settings:saveSetting(M.KEY,M.normalize(c));G_reader_settings:flush()
end
function M.label(id)
 local a={continue={tr("Продолжить чтение","Continue reading")},next_series={tr("Следующие книги серий","Next in series")},to_read={tr("К прочтению","To read")},recent={tr("Недавно добавленные","Recently added")},finished={tr("Прочитанные","Finished")}}
 return a[id] and a[id][1] or id
end
function M.isFinished(b) return b.reading_status=="complete" end
function M.isReading(b)
 return b.reading_status=="reading" or (b.reading_status~="complete" and b.reading_status~="abandoned" and (tonumber(b.percent_finished) or 0)>0)
end
function M.status(b)
 if M.isFinished(b) then return tr("Прочитано","Finished") end
 if b.reading_status=="abandoned" then return tr("Отложено","On hold") end
 if M.isReading(b) then
  local p=tonumber(b.percent_finished)
  return tr("Читается","Reading")..(p and (" "..string.format("%.0f%%",math.max(0,math.min(1,p))*100)) or "")
 end
 return tr("Не прочитано","Unread")
end
local function author(b)
 local a=tostring(b.authors or ""):gsub("^%s+",""):gsub("%s+$","")
 return a
end
local function key(b,s) return author(b).."\0"..s.path end
function M.seriesGroups(books)
 local groups={}
 for _,b in ipairs(books) do
  for _,s in ipairs(Meta.series(b)) do
   if type(s.path)=="string" and s.path~="" then
    local k=key(b,s);local g=groups[k]
    if not g then g={name=s.path,author=author(b),rows={}};groups[k]=g end
    local n=tonumber(s.number)
    if n and (n~=n or n<=0 or n>100000 or n==math.huge) then n=nil end
    g.rows[#g.rows+1]={book=b,number=n}
   end
  end
 end
 for _,g in pairs(groups) do
  table.sort(g.rows,function(a,b)
   if a.number~=b.number then return (a.number or math.huge)<(b.number or math.huge) end
   return tostring(a.book.path or a.book.id)<tostring(b.book.path or b.book.id)
  end)
  g.reliable=g.author~="";g.finished=0;g.gaps={};local prev
  for _,row in ipairs(g.rows) do
   if not row.number or row.number==prev then g.reliable=false end
   if M.isFinished(row.book) then g.finished=g.finished+1 end
   if prev and row.number and prev%1==0 and row.number%1==0 and row.number>prev+1 then g.gaps[#g.gaps+1]={prev+1,row.number-1} end
   prev=row.number
  end
  if not g.reliable then g.gaps={} end
 end
 return groups
end
function M.nextBook(g,current)
 if not g or not g.reliable then return nil end
 if current then
  for i,row in ipairs(g.rows) do
   if row.book.path==current and i<#g.rows then
    if not M.isFinished(row.book) then return nil end
    local nextrow=g.rows[i+1]
    if nextrow.number==row.number+1 and not M.isFinished(nextrow.book) and nextrow.book.reading_status~="abandoned" then return nextrow.book end
   end
  end
 else
  local previous
  for _,row in ipairs(g.rows) do
   if not M.isFinished(row.book) then
    if previous and row.number==previous+1 and row.book.reading_status~="abandoned" then return row.book end
    return nil
   end
   previous=row.number
  end
 end
end
function M.shelfBooks(ui,id,books,saved,groups)
 books=books or ui.repo:listCatalogBooks()
 local out={}
 if id=="to_read" then
  for _,b in ipairs(ui.repo:listFavoriteBooks("to_read")) do if not M.isFinished(b) then out[#out+1]=b end end
 elseif id=="next_series" then
  local seen={}
  for _,g in pairs(groups or M.seriesGroups(books)) do
   local b=M.nextBook(g)
   if b and not seen[b.path] then out[#out+1]=b;seen[b.path]=true end
  end
 else
  local now=os.time();local lower=require("util").stringLower
  for _,b in ipairs(books) do
   local take
   if id=="continue" then take=M.isReading(b)
   elseif id=="finished" then take=M.isFinished(b)
   elseif id=="recent" then take=(tonumber(b.added_at) or 0)>now-30*86400
   elseif saved then
    take=(not saved.unread or not M.isFinished(b)) and Filters.matches(b,saved.filters,nil,now,lower)
    if take and saved.query then take=lower(ui:bookSearchText(b)):find(lower(saved.query),1,true)~=nil end
   end
   if take then out[#out+1]=b end
  end
 end
 if require("libraryxsettings").get("hide_duplicates") then out=Filters.hideDuplicates(out,require("util").stringLower) end
 return out
end
local function UI() return require("ui/uimanager") end
local function info(msg) UI():show(require("ui/widget/infomessage"):new{text=msg}) end
local function confirm(msg,fn) UI():show(require("ui/widget/confirmbox"):new{text=msg,ok_callback=fn}) end
local function choice(title,rows) return require("libraryxchoices").show(title,rows) end
local function input(title,initial,fn)
 local d;d=require("ui/widget/inputdialog"):new{title=title,input=initial or "",allow_newline=false,buttons={{
  {text=tr("Отмена","Cancel"),callback=function()UI():close(d)end},
  {text=tr("Сохранить","Save"),is_enter_default=true,callback=function()
   if fn(d:getInputText())~=false then UI():close(d) end
  end}}}}
 UI():show(d);d:onShowKeyboard()
end
function M.refreshRoot(ui)
 local root=ui.plugin.library_menu
 if root and not root.closed and UI():isWidgetShown(root) then
  root.full_item_table=ui:rootItems();root:switchItemTable(nil,root.full_item_table,root.first or 1)
 end
end
function M.openShelf(ui,id,saved,books)
 local list=books or M.shelfBooks(ui,id,nil,saved)
 local title=saved and saved.name or M.label(id)
 return ui:showBooks(title,list,{sort_mode=id=="continue" and "recent" or id=="recent" and "added" or "title",logical_blocks=true,route=nil})
end
function M.uiFor(plugin)
 return plugin.library_ui or require("libraryui").new(plugin)
end
function M.openSettings(plugin,route)
 local ok,c=pcall(require,"readerxsettings")
 if ok and c.openLibrary and c.openLibrary(plugin,route) then return true end
 info(tr("Настройки ReaderX недоступны. Установи полный комплект ReaderX Suite.","ReaderX settings unavailable. Install the complete ReaderX Suite."))
 return false
end
function M.configure(ui)
 return M.openSettings(ui.plugin,"library_shelves")
end
function M.available(plugin)
 local opds=plugin and plugin.ui and plugin.ui.opds
 return opds~=nil and opds.onShowOPDSCatalog~=nil
end
function M.rootEntry(id,caption,subtitle,icon,callback,help)
 return {readerx_feature=id,text=caption,libraryx_outline=icon,libraryx_subtitle=subtitle,callback=callback,
  hold_callback=function()info(help or (caption.."\n"..subtitle))end}
end
function M.saveFilter(ui)
 input(tr("Название полки из текущих фильтров","Name shelf from current filters"),"",function(name)
  name=text(name,192);if not name then info(tr("Недопустимое имя","Invalid name"));return false end
  local c=M.load();for _,s in ipairs(c.saved) do if s.name==name then info(tr("Имя уже используется","Name already used"));return false end end
  if #c.saved>=20 then info(tr("Достигнут лимит 20 полок","20 shelf limit"));return false end
  c.saved[#c.saved+1]={name=name,filters=Filters.normalize(ui.filters),query=ui.root_query};M.save(c);M.refreshRoot(ui);return true
 end)
end
function M.showShelves(ui)
 local c=M.load();local books=ui.repo:listCatalogBooks();local groups=M.seriesGroups(books);local rows={}
 for _,id in ipairs(c.order) do if not c.hidden[id] then
  local list=M.shelfBooks(ui,id,books,nil,groups);rows[#rows+1]={text=M.label(id),value=tostring(#list),action=function()M.openShelf(ui,id,nil,list)end}
 end end
 for _,s in ipairs(c.saved) do local list=M.shelfBooks(ui,"saved",books,s,groups)
  rows[#rows+1]={text=s.name,value=tostring(#list),action=function()M.openShelf(ui,"saved",s,list)end}
 end
 rows[#rows+1]={text=tr("Сохранить текущие фильтры как полку","Save current filters as shelf"),action=function()M.saveFilter(ui)end}
 rows[#rows+1]={text=tr("Настройки полок","Shelf settings"),action=function()M.configure(ui)end}
 rows[#rows+1]={text=tr("Как работают полки","How shelves work"),action=function()M.openSettings(ui.plugin,"library_shelves_help")end}
 choice(tr("Умные полки","Smart shelves"),rows)
end
function M.rootItems(ui,items)
 local c=M.load();local pending=G_reader_settings:readSetting("readerx_library_download_pending",false)
 local out={}
 if items[1] then out[#out+1]=items[1] end
 out[#out+1]=M.rootEntry("shelves",tr("Умные полки","Smart shelves"),tr("Подборки по статусам и фильтрам","Reading states and saved filters"),"folder",function()M.showShelves(ui)end,
  tr("Автоматические подборки индексированных книг. Настройки: Библиотека → Умные полки.","Dynamic collections of indexed books. Settings: Library → Smart shelves."))
 out[#out+1]=M.rootEntry("network",tr("Сетевая библиотека (OPDS)","Network library (OPDS)"),
  M.available(ui.plugin) and tr("Каталоги, поиск и загрузка книг","Catalogs, search and downloads") or tr("Требуется плагин OPDS","Native OPDS plugin required"),
  "folder",function()M.openNetwork(ui,ui.root_query)end,
  tr("Удалённые каталоги через штатный OPDS. CrossPoint не нужен. Адреса и папка загрузок: Настройки библиотеки → Сетевая библиотека.","Remote catalogs via native OPDS; no CrossPoint required. Configure addresses and downloads in Library settings → Network library."))
 out[#out+1]=M.rootEntry("settings",tr("Настройки библиотеки","Library settings"),tr("Полки, серии, сеть и оформление","Shelves, series, network and appearance"),"settings",
  function()M.openSettings(ui.plugin,"library_settings")end)
 if pending then out[#out+1]=M.rootEntry("index_downloads",tr("Добавить загруженные книги в индекс","Index downloaded books"),
  tr("Обновить локальный каталог","Update local catalog"),"scan",function()ui.plugin:scanLibrary(false)end) end
 if c.home then
  for _,id in ipairs(c.order) do if not c.hidden[id] then out[#out+1]=M.rootEntry("shelf:"..id,M.label(id),tr("Умная полка","Smart shelf"),"folder",function()M.openShelf(ui,id)end) end end
  for _,saved in ipairs(c.saved) do out[#out+1]=M.rootEntry("saved:"..saved.name,saved.name,tr("Сохранённые фильтры","Saved filters"),"folder",function()M.openShelf(ui,"saved",saved)end) end
 end
 for i=2,#items do out[#out+1]=items[i] end
 return out
end
function M.showSeries(ui,g,current)
 local rows={}
 local nextbook=M.nextBook(g,current) or (not current and M.nextBook(g))
 if nextbook then rows[#rows+1]={text=tr("Следующая книга","Next book"),subtitle=nextbook.title,outline="book",callback=function()ui:showBookDetails(nextbook)end} end
 if current and ui.plugin.ui.document and ui.plugin.ui.document.file==current then
  rows[#rows+1]={text=tr("Отметить прочитанной и выбрать следующую","Mark finished and choose next"),outline="book",callback=function()
   confirm(tr("Отметить текущую книгу прочитанной?","Mark this book finished?"),function()
    local status=ui.plugin.ui.status
    if status and status.markBook then status:markBook(true);M.offerNext(ui.plugin,true) end
   end)
  end}
 end
 for _,r in ipairs(g.rows) do
  local b=r.book
  rows[#rows+1]={text=(r.number and "#"..r.number.." " or "")..(b.title or b.path),
   subtitle=M.status(b),outline="book",callback=function()ui:showBookDetails(b)end}
 end
 for _,gap in ipairs(g.gaps) do
  rows[#rows+1]={text=tr("Возможный пропуск: ","Possible numbering gap: ")..gap[1]..(gap[1]~=gap[2] and "–"..gap[2] or ""),subtitle=tr("По локальным метаданным","From local metadata"),callback=function()info(tr("Это предположение по нумерации, не доказательство отсутствия книги.","This is a numbering inference, not proof of a missing book."))end}
 end
 if not g.reliable then rows[#rows+1]={text=tr("Порядок неоднозначен","Ambiguous order"),subtitle=tr("Автоматический выбор отключён","Automatic next disabled"),callback=function()end} end
 ui:showCatalogList{title=g.name.." ("..g.finished.."/"..#g.rows..")",rows=rows,kind="readerx_series_progress",fixed_order=true,alphabet_enabled=false,show_more=false,recreate=function()M.showSeries(ui,g,current)end}
end
function M.progressRow(ui,books,series)
 local groups={}
 for _,g in pairs(M.seriesGroups(books)) do if g.name==series then groups[#groups+1]=g end end
 if #groups==0 then return end
 local total,finished=0,0
 for _,g in ipairs(groups) do total=total+#g.rows;finished=finished+g.finished end
 return {text=tr("Прогресс серии: ","Series progress: ")..finished.."/"..total,libraryx_outline="folder",callback=function()
  if #groups==1 then M.showSeries(ui,groups[1]) else local rows={};for _,g in ipairs(groups) do rows[#rows+1]={text=g.author~="" and g.author or g.name,action=function()M.showSeries(ui,g)end} end;choice(tr("Выбрать серию","Select series"),rows) end
 end}
end
function M.groupsFor(ui,path)
 local groups=M.seriesGroups(ui.repo:listCatalogBooks());local found={}
 for _,g in pairs(groups) do
  for _,r in ipairs(g.rows) do if r.book.path==path then found[#found+1]=g;break end end
 end
 table.sort(found,function(a,b)return a.name<b.name end);return found
end
function M.openCurrentSeries(plugin)
 local path=plugin.ui.document and plugin.ui.document.file
 if not path then return false end
 local ui=plugin.library_ui or require("libraryui").new(plugin)
 local found=M.groupsFor(ui,path)
 if #found==0 then info(tr("Книга не найдена в индексированной серии.","Book is not in an indexed series."));return false end
 if #found==1 then M.showSeries(ui,found[1],path)
 else local rows={};for _,g in ipairs(found) do rows[#rows+1]={text=g.name,action=function()M.showSeries(ui,g,path)end} end;choice(tr("Серии книги","Book series"),rows) end
 return true
end
function M.offerNext(plugin,explicit)
 if not explicit or not plugin.ui or not plugin.ui.document then return end
 local file=plugin.ui.document.file
 local s=plugin.ui.doc_settings:readSetting("summary") or {}
 if s.status~="complete" then return end
 local ui=plugin.library_ui or require("libraryui").new(plugin)
 local found=M.groupsFor(ui,file);local candidates,seen={},{}
 for _,g in ipairs(found) do
  for _,r in ipairs(g.rows) do if r.book.path==file then r.book.reading_status="complete" end end
  local b=M.nextBook(g,file)
  if b and not seen[b.path] then candidates[#candidates+1]=b;seen[b.path]=true end
 end
 if #candidates==0 then if explicit=="manual" then info(tr("Следующая книга не определена по локальным метаданным.","No unambiguous next book in local metadata.")) end;return end
 local rows={}
 for _,b in ipairs(candidates) do rows[#rows+1]={text=b.title,action=function()ui:showBookDetails(b)end} end
 choice(tr("Следующая книга серии","Next in series"),rows)
end
function M.attach(plugin)
 local status=plugin.ui and plugin.ui.status
 if not status or type(status.markBook)~="function" or plugin.readerx_series_hook then return end
 local old=status.markBook;local raw=rawget(status,"markBook")
 local wrapper=function(o,auto,...)
  local result=old(o,auto,...)
  -- Native markBook(true) may be automatic end-of-book; do not offer on
  -- that route. Explicit toggle marks only after an actual user choice.
  if not auto and M.load().offer_next then UI():nextTick(function()
   if plugin.ui and plugin.ui.document then M.offerNext(plugin,true) end
  end) end
  return result
 end
 plugin.readerx_series_hook={status=status,raw=raw,wrapper=wrapper};status.markBook=wrapper
end
function M.detach(plugin)
 local h=plugin.readerx_series_hook
 if h and h.status.markBook==h.wrapper then h.status.markBook=h.raw end
 plugin.readerx_series_hook=nil
end
-- CrossPoint exposes OPDS separately from KOSync. Never reuse the sync
-- password hash as a catalog password; the reader's owner enters it.
function M.addSyncCatalog(ui)
 local host=ui.plugin.ui
 local ok,Sync=pcall(require,"readerxsync")
 local plugin=ok and Sync.find(host)
 local servers=plugin and plugin.store:getEnabledServers() or {}
 local function open(server)
  local base=server and server.url or ""
  local url=base:match("^https://") and base:gsub("/+$","").."/opds" or ""
  if not M.openNetwork(ui) then return end
  local browser=host.opds.opds_browser
  local d
  d=require("ui/widget/multiinputdialog"):new{
   title=tr("OPDS сервера синхронизации","Sync server OPDS"),
   fields={
    {description=tr("Имя каталога","Catalog name"),text=server and server.name or "CrossPoint OPDS"},
    {description=tr("HTTPS-адрес OPDS","HTTPS OPDS URL"),text=url,hint="https://server.example/opds"},
    {description=tr("Имя пользователя","Username"),text=server and server.username or ""},
    {description=tr("Пароль синхронизации (не WebDAV)","Sync password (not WebDAV)"),text_type="password",text=""},
   },
   buttons={{
    {text=tr("Отмена","Cancel"),id="close",callback=function()UI():close(d)end},
    {text=tr("Сохранить","Save"),is_enter_default=true,callback=function()
     local f=d:getFields()
     if f[1]=="" or not f[2]:match("^https://[^/%s]+/[^%s]+$") or f[2]:find("@",1,true) or f[3]=="" or f[4]=="" then
      info(tr("Введи HTTPS-адрес, название каталога, логин и пароль.","Enter HTTPS URL, catalog name, username and password."));return
     end
     f[5]=false;f[6]=false
     local existing
     for i,item in ipairs(browser.servers or {}) do
      if item.url==f[2] and item.username==f[3] then existing={idx=i+1};break end
     end
     browser:editCatalogFromInput(f,existing)
     UI():close(d)
    end}
   }}
  }
  UI():show(d);d:onShowKeyboard()
 end
 if #servers<=1 then return open(servers[1]) end
 local rows,d={}
 for _,s in ipairs(servers) do rows[#rows+1]={{text=s.name or s.url,callback=function()UI():close(d);open(s)end}} end
 rows[#rows+1]={{text=tr("Указать адрес вручную","Enter URL manually"),callback=function()UI():close(d);open()end}}
 rows[#rows+1]={{text=tr("Отмена","Cancel"),callback=function()UI():close(d)end}}
 d=require("ui/widget/buttondialog"):new{title=tr("Выбрать сервер OPDS","Select OPDS server"),buttons=rows}
 UI():show(d)
end
function M.openNetwork(ui,query,add_catalog)
 local host=ui.plugin.ui;local opds=host and host.opds
 if not opds or not opds.onShowOPDSCatalog then info(tr("OPDS недоступен. Включи OPDS в управлении плагинами KOReader и перезапусти приложение. Локальная библиотека продолжает работать.","OPDS unavailable. Enable OPDS in KOReader plugin management and restart. The local library remains available."));return false end
 local cfg=M.load();local root=ui.plugin:getLibraryRoot()
 if cfg.opds_root and root and require("libs/libkoreader-lfs").attributes(root,"mode")=="directory" then
  -- Explicit opt-in; use native download preference, no parallel downloader.
  G_reader_settings:saveSetting("download_dir",root);G_reader_settings:flush()
 end
 opds:onShowOPDSCatalog()
 local browser=opds.opds_browser
 if not browser then return false end
 if add_catalog then
  if type(browser.addEditCatalog)=="function" then browser:addEditCatalog()
  else info(tr("Открой меню OPDS и выбери добавление каталога.","Open the OPDS menu and choose Add catalog.")) end
 end
 if query and query~="" and type(browser.searchCatalog)=="function" then
  local old=browser.searchCatalog;local raw=rawget(browser,"searchCatalog")
  browser.searchCatalog=function(o,...)
   local result=old(o,...)
   local dialog=UI():getTopmostVisibleWidget()
   if dialog and dialog.setInputText then dialog:setInputText(query);query=nil;browser.searchCatalog=raw end
   return result
  end
 end
 local callback=browser.file_downloaded_callback
 browser.file_downloaded_callback=function(file)
  if type(file)=="string" and type(root)=="string" and file:sub(1,#root:gsub("/+$","")+1)==root:gsub("/+$","").."/" then
   G_reader_settings:saveSetting("readerx_library_download_pending",true);G_reader_settings:flush();M.refreshRoot(ui)
  end
  if callback then return callback(file) end
 end
 return true
end
function M.search(ui,menu)
 local d;d=require("ui/widget/inputdialog"):new{title=tr("Поиск книг","Search books"),input=menu.current_query or "",allow_newline=false,buttons={{
  {text=tr("Отмена","Cancel"),callback=function()UI():close(d)end},
  {text=tr("Локально","Local"),is_enter_default=true,callback=function()local q=d:getInputText();UI():close(d);menu:applySearch(q)end},
 },{{text=tr("Сетевой каталог OPDS","Network OPDS catalog"),callback=function()local q=d:getInputText();UI():close(d);M.openNetwork(ui,q)end}},
 {{text=tr("Очистить","Clear"),callback=function()UI():close(d);menu:applySearch("")end}}}}
 require("libraryxlifecycle").track(d);UI():show(d);d:onShowKeyboard()
end
return M
