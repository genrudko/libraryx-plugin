-- Explicit cloud operations use KOReader's cancellable subprocess dialog.
local UI=require("ui/uimanager")
local M={}
local function t(c,a,b)return c:t(a,b)end
local function info(c,a,b)c:info(t(c,a,b))end
local function fields(c,title,values,apply,remember,checked,saveLabel)
 local d,check
 d=require("ui/widget/multiinputdialog"):new{title=title,fields=values,buttons={{
  {text=t(c,"Отмена","Cancel"),id="close",callback=function()UI:close(d)end},
  {text=(remember or saveLabel) and t(c,"Сохранить","Save") or t(c,"Продолжить","Continue"),is_enter_default=true,callback=function()
   local x=d:getFields()
   local ok,msg=apply(x,d,check and check.checked or false)
   if ok==false then c:info(msg)end
  end}}}}
 if remember then
  check=require("ui/widget/checkbutton"):new{text=remember,checked=checked==true,parent=d}
  d:addWidget(check)
 end
 UI:show(d);d:onShowKeyboard()
end
local function options(config)
 return {password=config and config.password,key=config and config.key,
  remember_password=true,remember_key=config and config.remember_key,encrypt=not config or config.encrypt~=false}
end
function M.configure(c,v,B,Cloud,roots,config)
 fields(c,t(c,"Подключение WebDAV","WebDAV connection"),{
  {description=t(c,"HTTPS-адрес папки","HTTPS collection URL"),text=config and config.url or "",hint="https://host.example/ReaderX/"},
  {description=t(c,"Имя пользователя","Username"),text=config and config.user or ""},
  {description=config and config.password~=nil and t(c,"Пароль (пусто — оставить для того же адреса и логина)","Password (blank keeps it for the same URL and username)") or t(c,"Пароль WebDAV","WebDAV password"),text_type="password",text=""},
 },function(x,d)
  local ok,new=pcall(Cloud.config,x[1],x[2])
  if not ok then return false,t(c,"Неверный HTTPS-адрес или имя пользователя.","Invalid HTTPS URL or username.")end
  local same=config and config.url==new.url and config.user==new.user
  local o=options(config)
  o.password=same and x[3]=="" and config.password or x[3];o.remember_password=true
  local saved=pcall(Cloud.save,roots,new.url,new.user,o)
  if not saved then return false,t(c,"Не удалось сохранить подключение.","Could not save connection.")end
  UI:close(d);v:refresh();return true
 end,nil,nil,true)
end
function M.configureKey(c,v,Cloud,roots,config)
 fields(c,t(c,"Пароль шифрования архива","Archive encryption password"),{
  {description=t(c,"Новый пароль (от 12 символов ASCII)","New password (12+ ASCII characters)"),text_type="password",text=""},
  {description=t(c,"Повтори пароль","Repeat password"),text_type="password",text=""},
 },function(x,d,remember)
  if not require("readerxcloudcrypto").validPassword(x[1]) or x[1]~=x[2] then
   return false,t(c,"Пароль слишком короткий или не совпадает. Без него восстановление невозможно.","Password too short or mismatched. Recovery requires it.")
  end
  local o=options(config);o.key=x[1];o.remember_key=remember
  if not pcall(Cloud.save,roots,config.url,config.user,o) then return false,t(c,"Не удалось сохранить пароль.","Could not save password.")end
  UI:close(d);v:refresh();return true
 end,t(c,"Запомнить пароль на читалке","Remember password on reader"),config.remember_key)
end
function M.auth(c,Cloud,roots,config,need_key,new_key,fn)
 local pwd,key=config.password,config.key
 -- Promote a password already entered in this process to the local account.
 if pwd~=nil and not config.remember_password then
  local saved,updated=pcall(Cloud.save,roots,config.url,config.user,options(config))
  if not saved then return info(c,"Не удалось сохранить пароль WebDAV.","Could not save WebDAV password.")end
  config.remember_password=updated.remember_password
 end
 if pwd~=nil and (not need_key or key~=nil) then fn(pwd,key);return end
 local values,pi,ki,repeat_index={}
 if pwd==nil then
  pi=#values+1;values[pi]={description=t(c,"Пароль WebDAV","WebDAV password"),text_type="password",text=""}
 end
 if need_key and key==nil then
  ki=#values+1;values[ki]={description=t(c,"Пароль шифрования (от 12 символов ASCII)","Encryption password (12+ ASCII characters)"),text_type="password",text=""}
  if new_key then repeat_index=#values+1;values[repeat_index]={description=t(c,"Повтори пароль шифрования","Repeat encryption password"),text_type="password",text=""}end
 end
 fields(c,t(c,"Доступ к облачным копиям","Cloud backup access"),values,function(x,d)
  local entered=ki and x[ki] or key
  if need_key and (not require("readerxcloudcrypto").validPassword(entered) or repeat_index and entered~=x[repeat_index]) then
   return false,t(c,"Пароль шифрования слишком короткий или не совпадает.","Encryption password is too short or does not match.")
  end
  if pi then
   local o=options(config);o.password=x[pi]
   local saved,updated=pcall(Cloud.save,roots,config.url,config.user,o)
   if not saved then return false,t(c,"Не удалось сохранить пароль WebDAV.","Could not save WebDAV password.")end
   config.password=updated.password;config.remember_password=updated.remember_password
  end
  UI:close(d);fn(config.password or "",entered);return true
 end)
end
function M.run(c,v,Cloud,roots,config,op,password,key,name,encrypted,done)
 if c.cloud_running or v.closed then return end
 require("ui/network/manager"):runWhenConnected(function()
  if not v.closed then M.runConnected(c,v,Cloud,roots,config,op,password,key,name,encrypted,done)end
 end)
end
function M.runConnected(c,v,Cloud,roots,config,op,password,key,name,encrypted,done)
 if c.cloud_running then return info(c,"Операция уже выполняется.","An operation is already running.")end
 local good,work=pcall(Cloud.work,roots)
 if not good then return info(c,"Не удалось подготовить локальный накопитель.","Could not prepare local storage.")end
 c.cloud_running=true
 local Trap=require("ui/trapper")
 local fresh=require("device"):isKindle()
 local task={roots=roots,url=config.url,user=config.user,password=password,key=key,op=op,name=name,encrypt=encrypted~=false}
 local phaseNames={
  ["startup"]=t(c,"Запуск","Startup"),["worker startup"]=t(c,"Запуск отдельного процесса","Starting isolated worker"),
  ["inspect"]=t(c,"Проверка ZIP","ZIP validation"),["encrypt"]=t(c,"Шифрование","Encryption"),
  ["hash"]=t(c,"Контрольная сумма","Checksum"),["upload PUT"]=t(c,"Загрузка на сервер (PUT)","Upload (PUT)"),
  ["verify GET"]=t(c,"Проверка загруженных данных (GET)","Verify uploaded data (GET)"),
  ["publish MOVE"]=t(c,"Публикация архива (MOVE)","Publish archive (MOVE)"),
  ["upload response"]=t(c,"Ожидание ответа сервера","Waiting for server response"),["save"]=t(c,"Сохранение на устройстве","Saving on device"),
  ["download GET"]=t(c,"Скачивание (GET)","Download (GET)"),["decrypt"]=t(c,"Расшифровка","Decryption"),
  ["list PROPFIND"]=t(c,"Запрос списка WebDAV (PROPFIND)","WebDAV listing (PROPFIND)"),["done"]=t(c,"Получение результата","Receiving result")
 }
 Trap:wrap(function()
  -- Use the simple-string contract instead of serializing arbitrary Lua
  -- return values. On Kindle, exec a fresh bundled LuaJIT inside the
  -- cancellable process group, isolating libcrypto/LuaSec/libarchive state.
  local dialog,close_progress=require("readerxprogress").watch(c,Cloud,work,t(c,"Облачные бэкапы","Cloud backups"))
  local called,finished,raw=pcall(Trap.dismissableRunInSubprocess,Trap,function()
   if fresh then
    return require("readerxcloudworker").run(Cloud,task,work)
   end
   return Cloud.dispatch(task,work)
  end,dialog,true)
  close_progress()
  local phase=Cloud.lastPhase(work)
  -- If the child wrote a result but the native pipe produced no output,
  -- recover its explicit outcome before removing temporary files.
  if called and finished and (type(raw)~="string" or raw=="") then
   local f=io.open(work..".result.part","rb")
   if f then raw=f:read(262145);f:close()end
  end
  local parsed,result=pcall(function()
   assert(type(raw)=="string" and #raw<=262144 and #raw>0)
   local x=require("json").decode(raw);assert(type(x)=="table" and type(x.ok)=="boolean");return x
  end)
  c.cloud_running=false
  Cloud.cleanup(work)
  if v.closed then return end
  v:refresh()
  if not called then return info(c,"Не удалось запустить облачную операцию.","Could not start the cloud operation.")end
  if not finished then return info(c,"Операция отменена. Готовые локальные копии сохранены; незавершённая загрузка не показывается в облаке.","Cancelled. Finished local backups remain; incomplete uploads are not listed in the cloud.")end
  if not parsed or not result.ok then
   local why=parsed and tostring(result.error or "") or t(c,"Фоновый процесс завершился без результата.","Background process exited without a result.")
   local where=parsed and result.phase or phase
   local msg=t(c,"Облачная операция не завершена: ","Cloud operation failed: ")..(phaseNames[where] or tostring(where)).."\n"..why
   if why:find("WebDAV HTTP 401",1,true) then
    -- Only an explicit authentication rejection invalidates the remembered
    -- credential; network failures must never force password re-entry.
    local current=Cloud.load(roots)
    if current and current.url==config.url and current.user==config.user and current.password==password then
     local o=options(current);o.password=nil
     if pcall(Cloud.save,roots,current.url,current.user,o)then
      config.password=nil;config.remember_password=false;v:refresh()
      msg=msg.."\n"..t(c,"Сервер отклонил пароль. Введи новый при следующей операции.","Server rejected the password. Enter a new one next time.")
     end
    end
   end
   local yes,logger=pcall(require,"logger");if yes then logger.warn("ReaderX cloud",op,where,why)end
   return c:info(msg)
  end
  done(result.result)
 end)
end
function M.page(c,frame,v,h)
 local r=c.owner;local route=frame.route;local a=frame.args
 local t=function(x,y)return c:t(x,y)end
 local note,nav,action,section,toggle=h.note,h.nav,h.action,h.section,h.toggle
 local ok,Cloud=pcall(require,"readerxcloud")
 local title=t("Облачные бэкапы","Cloud backups")
 local function diagnostic(label,reason)
  local uok,updater=pcall(require,"readerxupdater")
  local vok,revision=pcall(function()return require("version"):getCurrentRevision()end)
  local details="ReaderX "..tostring(uok and updater.VERSION or "?").."\nKOReader "..tostring(vok and revision or "?").."\n"..tostring(reason)
  local good,logger=pcall(require,"logger");if good then logger.warn(label,details)end
  action("cloud_diagnostic",t("Причина ошибки","Error details"),function()c:info(details)end,t("Показать техническую диагностику","Show technical diagnostics"))
 end
 if not ok then
  note("cloud_unavailable",t("Не удалось загрузить облачный модуль","Could not load cloud module"),t("Это не обязательно ошибка шифрования. Отправка отключена.","This is not necessarily a crypto error. Upload is disabled."))
  diagnostic("ReaderX cloud initialization failed",Cloud)
  return title
 end
 local crypto_ok,crypto_detail=require("readerxcloudcrypto").available()
 if not crypto_ok then
  note("cloud_unavailable",t("Шифрование недоступно","Encryption unavailable"),t("Самопроверка криптобиблиотеки не пройдена. Зашифрованные операции недоступны. Можно явно отключить шифрование новых архивов.","Crypto self-test failed. Encrypted operations are unavailable. Encryption of new backups can be explicitly disabled."))
  diagnostic("ReaderX cloud crypto unavailable",crypto_detail)
 end
 local B=require("readerxbackup");local roots=B.roots(r.ui.libraryx or r.libraryx)
 local config=Cloud.load(roots)
 local encrypted=not config or config.encrypt~=false
 local can_upload=not encrypted or crypto_ok
 local function idle()
  if c.cloud_running or r.styles and r.styles.preview_active or r.sync_bridge and r.sync_bridge:isBusy() then
   info(c,"Сначала заверши синхронизацию и сохрани оформление.","Finish sync and save style changes first.");return false
  end
  return true
 end
 local function create(compact,password,key)
  if not can_upload or not idle() then return end
  -- Create the verified ZIP in the same UI tick as the final settings
  -- flush, as the existing local backup does. A forked snapshot races
  -- with parent timers and SQLite writes. Only encryption/network fork.
  local good,path=require("readerxprogress").run(c,function(progress)
   if r.ui.saveSettings then r.ui:saveSettings()else UI:broadcastEvent(require("ui/event"):new("FlushSettings"))end
   G_reader_settings:flush()
   return B.create(roots,compact,progress)
  end)
  if not good then return c:info(t("Не удалось создать локальный архив: ","Could not create the local archive: ")..tostring(path))end
  local name=path:match("([^/]+)$")
  M.run(c,v,Cloud,roots,config,"upload",password,key,name,encrypted,function(n)
   c:info(t("Локальная и облачная копии готовы: ","Local and cloud backups ready: ")..n)
  end)
 end
 local function upload(name)
  if not can_upload or not idle()then return end
  M.auth(c,Cloud,roots,config,encrypted,true,function(password,key)
   M.run(c,v,Cloud,roots,config,"upload",password,key,name,encrypted,function(n)
    c:info(t("Архив отправлен и проверен: ","Archive uploaded and verified: ")..n)
   end)
  end)
 end
 if route=="cloud_backups" then
  note("cloud_scope",t("Облачное хранилище","Cloud storage"),t("WebDAV всегда через HTTPS. Пароль подключения сохраняется на читалке и не входит в архивы. Шифрование архива можно отключить.","WebDAV always uses HTTPS. Its password is saved on the reader and excluded from backups. Archive encryption is optional."))
  action("cloud_config",t("Адрес, логин и пароль WebDAV","WebDAV address, username and password"),function()M.configure(c,v,B,Cloud,roots,config)end,config and config.url or t("Не настроено","Not configured"))
  if config then
   toggle("cloud_encrypt",t("Шифрование облачных архивов","Encrypt cloud backups"),encrypted,function(value)
    local function save()
     local o=options(config);o.encrypt=value
     if not pcall(Cloud.save,roots,config.url,config.user,o)then return info(c,"Не удалось сохранить настройку.","Could not save setting.")end
     v:refresh()
    end
    if value then save()else
     c:confirm(t("Отключить шифрование новых копий? На сервер будут отправляться обычные ZIP, которые могут содержать учётные данные и историю чтения. HTTPS останется включён. Старые архивы не изменятся.","Disable encryption for new backups? Ordinary ZIP files may contain account data and reading history. HTTPS stays enabled. Existing backups are unchanged."),save)
    end
   end,encrypted and t("AES-256-GCM","AES-256-GCM") or t("Обычный ZIP · HTTPS","Ordinary ZIP · HTTPS"),not c.cloud_running)
   action("cloud_test",t("Проверить подключение","Test connection"),function()
    M.auth(c,Cloud,roots,config,false,false,function(password)
     M.run(c,v,Cloud,roots,config,"test",password,nil,nil,true,function()info(c,"Подключение и авторизация WebDAV работают.","WebDAV connection and authentication work.")end)
    end)
   end,config.password~=nil and (config.remember_password and t("Пароль сохранён","Password remembered") or t("Пароль на сеанс","Session password")) or t("Введи пароль один раз","Enter password once"))
   action("cloud_key",t("Пароль шифрования","Archive encryption password"),function()M.configureKey(c,v,Cloud,roots,config)end,
    config.key and (config.remember_key and t("Сохранён","Remembered") or t("На сеанс","Session only")) or t("Не задан","Not set"))
   action("cloud_forget",t("Забыть сохранённые пароли","Forget saved passwords"),function()
    c:confirm(t("Удалить оба локально сохранённых пароля? Архивы останутся; для восстановления потребуется исходный пароль шифрования.","Forget both local passwords? Archives remain; recovery needs the original encryption password."),function()
     if not pcall(Cloud.save,roots,config.url,config.user,{encrypt=encrypted}) then return info(c,"Не удалось удалить пароли.","Could not remove passwords.")end
     v:refresh()
    end)
   end,nil,config.password~=nil or config.key~=nil)
   section(t("СОЗДАНИЕ","CREATE"))
   action("cloud_compact",t("Создать облачную копию настроек","Create cloud settings backup"),function()
    M.auth(c,Cloud,roots,config,encrypted,true,function(password,key)create(true,password,key)end)
   end,encrypted and t("Локальная копия + зашифрованная выгрузка","Local backup + encrypted upload") or t("Локальная копия + ZIP по HTTPS","Local backup + ZIP over HTTPS"),can_upload)
   action("cloud_full",t("Создать полный облачный бэкап","Create full cloud backup"),function()
    M.auth(c,Cloud,roots,config,encrypted,true,function(password,key)create(false,password,key)end)
   end,t("Настройки, шрифты, плагины, данные чтения; без книг","Settings, fonts, plugins, reading data; no books"),can_upload)
   nav("cloud_local",t("Отправить существующий архив","Upload an existing archive"),"cloud_local",nil,nil,can_upload)
   section(t("ВОССТАНОВЛЕНИЕ","RESTORE"))
   action("cloud_browse",t("Открыть облачные архивы","Browse cloud archives"),function()
    M.auth(c,Cloud,roots,config,false,false,function(password)
     M.run(c,v,Cloud,roots,config,"list",password,nil,nil,true,function(rows)v:push("cloud_remote",{names=rows,url=config.url,user=config.user})end)
    end)
   end,t("Скачать, проверить и выбрать способ восстановления","Download, verify and choose restore mode"))
  else note("cloud_setup_hint",t("Нужна существующая папка WebDAV","An existing WebDAV folder is required"),t("Свой сервер, NAS или облако с HTTPS WebDAV. Подготовь папку на сервере и укажи её адрес.","Use your server, NAS or HTTPS WebDAV cloud. Create a folder on the server and enter its URL."))end
  note("cloud_manual",t("Ручное облачное копирование","Manual cloud backups"),t("Локальное расписание остаётся прежним. Облачные архивы автоматически не удаляются и не отправляются.","Local scheduling is unchanged. Cloud archives are not uploaded or deleted automatically."))
 elseif not config then note("cloud_missing",t("WebDAV не настроен","WebDAV not configured"))
 elseif route=="cloud_local" then
  title=t("Локальные архивы для отправки","Local archives to upload")
  local names=B.list(roots);for _,n in ipairs(B.listCompact(roots))do names[#names+1]=n end
  table.sort(names,function(x,y)return x:match("%-(%d+%-%d+)%-")>y:match("%-(%d+%-%d+)%-")end)
  if #names==0 then note("empty",t("Нет архивов","No backups"))end
  for i,name in ipairs(names)do
   action("cloud_upload:"..i,name,function()upload(name)end,name:match("^settings%-") and t("Компактный","Compact") or t("Полный","Full"),can_upload)
  end
 elseif route=="cloud_remote" then
  title=t("Облачные архивы","Cloud archives")
  if a.url~=config.url or a.user and a.user~=config.user then note("cloud_changed",t("Подключение изменилось; открой список заново","Connection changed; reopen the list"));return title end
  if #a.names==0 then note("empty",t("Нет облачных архивов","No cloud archives"))end
  for i,remote in ipairs(a.names)do
   local name,is_encrypted=Cloud.remoteInfo(remote)
   if name then
    local ready=not is_encrypted or crypto_ok
    local label=(name:match("^settings%-") and t("Настройки","Settings") or t("Полный","Full")).." · "..(is_encrypted and t("Зашифрован","Encrypted") or t("Без шифрования","Plain ZIP"))
    action("cloud_download:"..i,name,function()
     if not ready or not idle()then return end
     M.auth(c,Cloud,roots,config,is_encrypted,false,function(password,key)
      M.run(c,v,Cloud,roots,config,"download",password,key,name,is_encrypted,function(n)
       v:push("full_restore",{name=n,compact=n:match("^settings%-")~=nil})
      end)
     end)
    end,label,ready)
   end
  end
 end
 return title
end
return M
