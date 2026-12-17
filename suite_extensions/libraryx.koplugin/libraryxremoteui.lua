-- Remote catalog UI. Network jobs run in a cancellable child; SQLite and
-- publication of completed downloads stay in the native UI process.
local M={}
local R=require("libraryxremote")
local H=require("libraryxremotehttp")
local lfs=require("libs/libkoreader-lfs")
local UI=require("ui/uimanager")
local Choice=require("libraryxchoices")
local busy=false
local function tr(a,b)
 local lang=G_reader_settings:readSetting("libraryx_language","system")
 if lang=="system"then lang=G_reader_settings:readSetting("language","en")end
 return tostring(lang):lower():sub(1,2)=="ru" and a or b
end
local function info(msg)UI:show(require("ui/widget/infomessage"):new{text=msg})end
local function confirm(msg,fn)
 UI:show(require("ui/widget/confirmbox"):new{text=msg,ok_text=tr("Удалить копию","Remove copy"),cancel_text=tr("Оставить","Keep"),ok_callback=fn})
end
local function current()
 local r=require("apps/reader/readerui").instance
 return r and r.document and r.document.file
end
local function run(task,done,cleanup)
 if busy then info(tr("Дождись завершения текущей операции.","Another operation is running."));return end
 local network=require("ui/network/manager")
 network:runWhenConnected(function()
  if busy then return end;busy=true
  local T=require("ui/trapper")
  T:wrap(function()
   local called,finished,ok,result=pcall(T.dismissableRunInSubprocess,T,function()return pcall(task)end,
    tr("Сетевое хранилище: выполняется операция. Нажми для отмены.","Network storage: working. Tap to cancel."))
   busy=false
   if not called or not finished or not ok then
    if cleanup then cleanup()end
    if finished then info(tr("Операция не выполнена: ","Operation failed: ")..tostring(result or "network error"))
    else info(tr("Операция отменена.","Operation cancelled."))end
    return
   end
   local success,err=pcall(done,result)
   if not success then
    if cleanup then cleanup()end
    info(tr("Операция не завершена: ","Operation not completed: ")..tostring(err))
   end
  end)
 end)
end
local function form(title,fields,remember,submit)
 local d,check
 d=require("ui/widget/multiinputdialog"):new{title=title,fields=fields,buttons={{
  {text=tr("Отмена","Cancel"),id="close",callback=function()UI:close(d)end},
  {text=tr("Сохранить","Save"),is_enter_default=true,callback=function()
   local ok,err=pcall(submit,d:getFields(),check and check.checked or false)
   if not ok then info(tr("Ошибка: ","Error: ")..tostring(err));return end
   UI:close(d)
  end},
 }}}
 if remember then
  check=require("ui/widget/checkbutton"):new{text=tr("Запомнить пароль локально (без шифрования)","Remember password locally (unencrypted)"),checked=false,parent=d}
  d:addWidget(check)
 end
 require("libraryxlifecycle").track(d);UI:show(d);d:onShowKeyboard()
end
local function password(s,fn)
 local ok,p=pcall(R.password,s)
 if ok and p~=nil then return fn(p)end
 form(tr("Вход в хранилище","Storage sign-in"),{{description=tr("Пароль","Password"),text_type="password",text=""}},true,function(v,remember)
  R.setPassword(s,v[1],remember);UI:nextTick(function()fn(v[1])end)
 end)
end
local function refresh(ui)
 ui.counts=nil;ui.summary=nil
 if ui.refreshRoot then ui:refreshRoot()end
end
function M.label(path)
 if R.managed(path)then return lfs.symlinkattributes(path,"mode")=="file" and tr("Скачано","Downloaded") or tr("Облако","Cloud")end
end
function M.list(ui,s,downloaded)
 local out={}
 for _,b in ipairs(ui.repo:listCatalogBooks())do
  if R.managed(b.path) and (not s or b.path:sub(1,#R.root()+#s.id+2)==R.root().."/"..s.id.."/")
      and (downloaded==nil or (lfs.symlinkattributes(b.path,"mode")=="file")==downloaded)then out[#out+1]=b end
 end
 ui:showBooks(s and s.name or downloaded==true and tr("Скачанные книги","Downloaded books") or downloaded==false and tr("Только в облаке","Cloud only") or tr("Облачные книги","Cloud books"),out,{})
end
function M.download(ui,book,done)
 if busy then return info(tr("Дождись завершения текущей операции.","Another operation is running."))end
 local e=R.lookup(ui.repo,book.path)
 if not e then return info(tr("Запись сетевой книги не найдена.","Remote book record not found."))end
 if lfs.symlinkattributes(e.path,"mode")=="file"then if done then done(book)end;return end
 if not e.available then return info(tr("Книга больше недоступна в каталоге. История сохранена.","Book no longer available in the catalog. History is preserved."))end
 local s=assert(R.source(ui.repo,e.source))
 password(s,function(pwd)
  local good,tmp=pcall(R.prepare,ui.repo,e)
  if not good then return info(tr("Не удалось подготовить загрузку: ","Cannot prepare download: ")..tostring(tmp))end
  run(function()return R.download(s,pwd,e,tmp)end,function(digest)
   R.finish(ui.repo,e,tmp,digest)
   -- The verified book can now enrich the filename-only catalog locally.
   -- Metadata extraction failure never loses the catalog record.
   local ok,indexer=pcall(require,"indexer")
   if ok then pcall(function()indexer.new(ui.plugin.ui,ui.repo):indexFile(e.path,nil,os.time())end)end
   R.restoreDisplay(ui.repo,e)
   refresh(ui)
   if done then done(R.book(ui.repo,e.path) or book)else info(tr("Книга скачана. Доступна без интернета.","Book downloaded and available offline."))end
  end,function()if lfs.symlinkattributes(tmp,"mode")=="file"then os.remove(tmp)end end)
 end)
end
function M.remove(ui,book)
 local e=R.lookup(ui.repo,book.path)
 if not e then return end
 if e.pinned then return info(tr("Сначала сними закрепление.","Unpin this book first."))end
 confirm(tr("Удалить только скачанный файл? История, закладки и оригинал в облаке сохранятся.","Remove only the downloaded file? History, bookmarks and the cloud original remain."),function()
  local ok,err=pcall(R.removeLocal,ui.repo,e.path,current())
  if not ok then return info(tostring(err))end
  refresh(ui)
  if ui.reloadNavigation then ui:reloadNavigation()end
 end)
end
function M.actions(ui,menu,book)
 local e=R.lookup(ui.repo,book.path)
 if not e then return info(tr("Запись сетевой книги не найдена.","Remote book record not found."))end
 local cached=lfs.symlinkattributes(e.path,"mode")=="file"
 Choice.show(book.title or tr("Книга","Book"),{
  {text=tr("Читать","Read"),action=function()ui:openBook(menu,book)end,disabled=not cached and not e.available},
  {text=tr("Информация","Information"),action=function()ui:showBookDetails(book)end},
  {text=tr("Скачать для офлайн-чтения","Download for offline reading"),disabled=cached or not e.available,action=function()M.download(ui,book)end},
  {text=e.pinned and tr("Снять закрепление","Unpin offline copy") or tr("Хранить на устройстве","Keep on device"),action=function()
   R.pin(ui.repo,e,not e.pinned)
   if not e.pinned and not cached and e.available then M.download(ui,book)else refresh(ui)end
  end},
  {text=tr("Удалить только локальную копию","Remove only local copy"),disabled=not cached or e.pinned or not e.available or current()==e.path,action=function()M.remove(ui,book)end},
  {text=tr("Избранное","Favorites"),action=function()ui:showFavoriteDialog(book)end},
 })
end
function M.afterClose(plugin,file,percent,status)
 if not R.managed(file)then return end
 local repo=require("libraryrepo").new()
 local ok,e=pcall(R.lookup,repo,file)
 if ok and e and (tonumber(percent) or 0)>=1 then
  pcall(repo.updateReadingState,repo,file,os.time(),percent,"complete")
 end
 repo.storage:close()
 if not ok or not e or e.pinned or not e.available or (status~="complete" and (tonumber(percent) or 0)<1)
  or not G_reader_settings:readSetting("libraryx_remote_cleanup",true)
  or require("libraryxlifecycle").isExiting() or plugin.ui and plugin.ui.tearing_down then return end
 UI:nextTick(function()
  if current()==file or require("libraryxlifecycle").isExiting() or lfs.symlinkattributes(file,"mode")~="file"then return end
  confirm(tr("Книга прочитана. Освободить место? Будет удалён только скачанный файл; история и закладки сохранятся.",
   "Book finished. Free space? Only the downloaded file will be removed; history and bookmarks remain."),function()
   local r=require("libraryrepo").new();local success,err=pcall(R.removeLocal,r,file,current());r.storage:close()
   if not success then info(tostring(err))
   else
    local fm=require("apps/filemanager/filemanager").instance
    local lx=fm and fm.libraryx
    if lx and lx.refreshLibraryMenu then lx:refreshLibraryMenu()end
   end
  end)
 end)
end
function M.refreshSource(ui,s)
 password(s,function(pwd)
  run(function()return R.scan(s,pwd)end,function(entries)
   local count=R.apply(ui.repo,s,entries);refresh(ui)
   info(tr("Каталог обновлён. Книг: ","Catalog updated. Books: ")..count)
  end)
 end)
end
function M.importVigilante(ui,s)
 local Cloud=require("readerxcloud");local roots=require("readerxbackup").roots(ui.plugin)
 local cfg=Cloud.load(roots)
 if not cfg or cfg.url~="https://gptadmin.vigilante.website/dav/"then
  return info(tr("Сначала настрой наш WebDAV для облачных бэкапов (адрес gptadmin.vigilante.website/dav/). Индекс скачивается отдельно, без книг.",
   "Configure our cloud-backup WebDAV first (gptadmin.vigilante.website/dav/). The index is downloaded separately, without books."))
 end
 local function get(pwd)
  run(function()
   local chunks,n={},0
   local code=Cloud.request(cfg,pwd,"GET","libraryx-catalog.json",nil,nil,function(b)
    if b then n=n+#b;assert(n<=8*1024*1024,"catalog size limit");chunks[#chunks+1]=b end;return 1
   end)
   assert(code==200,"catalog HTTP "..tostring(code))
   local doc=require("json").decode(table.concat(chunks))
   return R.fromManifest(s,doc)
  end,function(entries)
   local count=R.apply(ui.repo,s,entries);refresh(ui)
   info(tr("Индекс VigilaNTe импортирован. Книг: ","VigilaNTe index imported. Books: ")..count)
  end)
 end
 if cfg.password~=nil then get(cfg.password)
 else form(tr("Пароль нашего WebDAV","Our WebDAV password"),{{description=tr("Пароль WebDAV (не Яндекс)","WebDAV password (not Yandex)"),text_type="password",text=""}},false,function(v)
  local ok=pcall(Cloud.save,roots,cfg.url,cfg.user,{password=v[1],remember_password=true,key=cfg.key,remember_key=cfg.remember_key,encrypt=cfg.encrypt})
  if not ok then return info(tr("Не удалось сохранить пароль WebDAV","Could not save WebDAV password"))end
  UI:nextTick(function()get(v[1])end)
 end)end
end
function M.showSource(ui,s)
 local rows={
  {text=tr("Книги источника","Source books"),action=function()M.list(ui,s)end},
  {text=tr("Обновить список файлов","Refresh file catalog"),disabled=not s.enabled,action=function()M.refreshSource(ui,s)end},
  {text=tr("Импорт готового индекса VigilaNTe","Import VigilaNTe book index"),disabled=not s.enabled or not s.url:match("^https://webdav%.yandex%.ru/"),action=function()M.importVigilante(ui,s)end},
  {text=tr("Скачанные книги","Downloaded books"),action=function()M.list(ui,s,true)end},
  {text=tr("Изменить пароль","Change password"),action=function()
   form(tr("Пароль хранилища","Storage password"),{{description=tr("Пароль","Password"),text_type="password",text=""}},true,function(v,r)R.setPassword(s,v[1],r)end)
  end},
  {text=tr("Адрес и логин","Address and username"),action=function()info(s.url.."\n"..s.user)end},
  {text=s.enabled and tr("Отключить источник","Disable source") or tr("Включить источник","Enable source"),action=function()
   UI:show(require("ui/widget/confirmbox"):new{text=tr("Записи прочитанных и скачанных книг сохраняются. После включения обнови каталог.","Read and downloaded book records are preserved. Refresh the catalog after enabling."),
    ok_callback=function()R.toggleSource(ui.repo,s,not s.enabled);refresh(ui);M.show(ui)end})
  end},
  {text=tr("Забыть пароль","Forget password"),action=function()R.forgetPassword(s);info(tr("Пароль удалён.","Password forgotten."))end},
 }
 Choice.show(s.name,rows)
end
function M.add(ui,preset)
 local title,url
 if preset=="yandex"then title="Яндекс Диск";url="https://webdav.yandex.ru/Books/"
 elseif preset=="bridge"then title=tr("Google Drive / другое облако","Google Drive / other cloud");url=""
 else title="WebDAV";url=""end
 form(tr("Добавить сетевое хранилище","Add network storage"),{
  {description=tr("Название","Name"),text=title},
  {description=tr("HTTPS-адрес папки с книгами","HTTPS URL of book folder"),text=url,hint="https://host.example/Books/"},
  {description=tr("Имя пользователя","Username"),text=""},
  {description=preset=="yandex" and tr("Пароль приложения WebDAV Яндекса","Yandex WebDAV app password") or tr("Пароль WebDAV","WebDAV password"),text_type="password",text=""},
 },true,function(v,remember)
  local s=R.addSource(ui.repo,v[1],v[2],v[3],v[4],remember);refresh(ui)
  UI:nextTick(function()M.showSource(ui,s)end)
 end)
end
function M.show(ui)
 local size,count=R.cacheUsage(ui.repo);local util=require("util")
 local rows={
  {text=tr("Все облачные книги","All cloud books"),action=function()M.list(ui)end},
  {text=tr("Скачанные книги","Downloaded books"),value=tostring(count),action=function()M.list(ui,nil,true)end},
  {text=tr("Только в облаке","Cloud only"),action=function()M.list(ui,nil,false)end},
  {text=tr("Лимит кэша","Cache limit"),value=util.getFriendlySize(size).." / "..util.getFriendlySize(R.quota()),action=function()
   local q={}
   for _,mb in ipairs{128,256,512,1024,2048,4096,8192}do
    q[#q+1]={text=mb.." MiB",checked=R.quota()==mb*1024*1024,radio=true,action=function()G_reader_settings:saveSetting("libraryx_remote_quota",mb*1024*1024);G_reader_settings:flush();M.show(ui)end}
   end
   Choice.show(tr("Максимум скачанных книг","Maximum downloaded books"),q)
  end},
  {text=tr("Предлагать удаление после прочтения","Offer removal after completion"),checked=G_reader_settings:readSetting("libraryx_remote_cleanup",true),keep_open=true,action=function(w)
   G_reader_settings:saveSetting("libraryx_remote_cleanup",not G_reader_settings:readSetting("libraryx_remote_cleanup",true));G_reader_settings:flush();UI:close(w);M.show(ui)
  end},
  {text=tr("Добавить WebDAV","Add WebDAV"),action=function()M.add(ui,"webdav")end},
  {text=tr("Добавить Яндекс Диск","Add Yandex Disk"),action=function()M.add(ui,"yandex")end},
  {text=tr("Google Drive и другие (WebDAV-шлюз)","Google Drive and others (WebDAV gateway)"),action=function()M.add(ui,"bridge")end},
  {text=tr("Справка","Help"),action=function()info(tr(
   "WebDAV и Яндекс: укажи HTTPS-папку. Яндекс требует пароль приложения. Google Drive, Dropbox и SFTP можно подключить через отдельно настроенный WebDAV-шлюз (например rclone); прямой OAuth этих провайдеров здесь не реализован. Каталог по именам файлов не скачивает книги. Готовый индекс VigilaNTe содержит подтверждённые метаданные. При открытии скачивается одна книга; удаление очищает только локальный файл, а не оригинал или историю. Пароли запоминаются незашифрованными вне архивов.",
   "WebDAV and Yandex: enter an HTTPS collection. Yandex requires an app password. Google Drive, Dropbox and SFTP require a separately configured WebDAV gateway (such as rclone); direct OAuth is not implemented. Filename catalogs do not download books. The VigilaNTe index contains verified metadata. Opening downloads one book. Removal clears only the local file, not the original or history. Remembered passwords are unencrypted and excluded from backups."))end},
 }
 for _,s in ipairs(R.sources(ui.repo))do rows[#rows+1]={text=s.name,value=not s.enabled and tr("Отключено","Disabled") or s.updated and os.date("%Y-%m-%d",s.updated) or tr("Нет индекса","Not indexed"),action=function()M.showSource(ui,s)end}end
 Choice.show(tr("Сетевые хранилища","Network storage"),rows)
end
return M
