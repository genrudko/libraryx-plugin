-- Explicit cloud operations use KOReader's cancellable subprocess dialog.
local UI=require("ui/uimanager")
local M={}
local function t(c,a,b)return c:t(a,b)end
local function info(c,a,b)c:info(t(c,a,b))end
local function fields(c,title,values,apply)
 local d
 d=require("ui/widget/multiinputdialog"):new{title=title,fields=values,buttons={{
  {text=t(c,"Отмена","Cancel"),id="close",callback=function()UI:close(d)end},
  {text=t(c,"Продолжить","Continue"),is_enter_default=true,callback=function()
   local x=d:getFields()
   local ok,msg=apply(x,d)
   if ok==false then c:info(msg)end
  end}}}}
 UI:show(d);d:onShowKeyboard()
end
function M.configure(c,v,B,Cloud,roots,config)
 fields(c,t(c,"Папка WebDAV","WebDAV collection"),{
  {description=t(c,"HTTPS-адрес существующей папки","HTTPS URL of an existing folder"),text=config and config.url or "",hint="https://host.example/ReaderX/"},
  {description=t(c,"Имя пользователя WebDAV","WebDAV username"),text=config and config.user or ""},
 },function(x,d)
  local ok=pcall(Cloud.save,roots,x[1],x[2])
  if not ok then return false,t(c,"Неверный HTTPS-адрес, имя пользователя или ошибка записи.","Invalid HTTPS URL, username or storage error.")end
  UI:close(d);v:refresh();return true
 end)
end
function M.auth(c,config,need_key,new_key,fn)
 local values={{description=t(c,"Пароль / пароль приложения WebDAV","WebDAV password / app password"),text_type="password",text=""}}
 if need_key then
  values[#values+1]={description=t(c,"Пароль шифрования архива (от 12 символов ASCII; лучше длинная фраза)","Archive encryption password (12+ ASCII characters; a long phrase is better)"),text_type="password",text=""}
  if new_key then values[#values+1]={description=t(c,"Повтори пароль шифрования","Repeat encryption password"),text_type="password",text=""}end
 end
 fields(c,t(c,"Доступ к облачным копиям","Cloud backup access"),values,function(x,d)
  if need_key and (not require("readerxcloudcrypto").validPassword(x[2]) or new_key and x[2]~=x[3]) then
   return false,t(c,"Пароль шифрования слишком короткий или не совпадает. Запомни его: восстановить без него нельзя.","Encryption password is too short or does not match. Keep it safe; recovery is impossible without it.")
  end
  UI:close(d);fn(x[1] or "",x[2]);return true
 end)
end
function M.run(c,v,Cloud,roots,task,done,partial)
 if c.cloud_running then return info(c,"Операция уже выполняется.","An operation is already running.")end
 local good,work=pcall(Cloud.work,roots)
 if not good then return info(c,"Не удалось подготовить локальный накопитель.","Could not prepare local storage.")end
 c.cloud_running=true
 local Trap=require("ui/trapper")
 Trap:wrap(function()
  local called,finished,ok,result=pcall(Trap.dismissableRunInSubprocess,Trap,function()
   return pcall(task,work)
  end,t(c,"Облачная копия: выполняется операция. Нажми для отмены.","Cloud backup operation in progress. Tap to cancel."))
  c.cloud_running=false
  Cloud.cleanup(work)
  if partial then os.remove(partial)end
  if v.closed then return end
  if not called then return info(c,"Не удалось запустить облачную операцию.","Could not start the cloud operation.")end
  if not finished then return info(c,"Операция отменена. Готовые локальные копии сохранены; незавершённая загрузка не показывается в облаке.","Cancelled. Finished local backups remain; incomplete uploads are not listed in the cloud.")end
  if not ok then return c:info(t(c,"Облачная операция не завершена: ","Cloud operation failed: ")..tostring(result or t(c,"нет ответа","no result")))end
  done(result)
 end)
end
function M.page(c,frame,v,h)
 local r=c.owner;local route=frame.route;local a=frame.args
 local t=function(x,y)return c:t(x,y)end
 local note,nav,action,section=h.note,h.nav,h.action,h.section
 local ok,Cloud=pcall(require,"readerxcloud")
 local title=t("Облачные бэкапы","Cloud backups")
 if not ok or not require("readerxcloudcrypto").available() then
  note("cloud_unavailable",t("Шифрование недоступно","Encryption unavailable"),t("Сборка KOReader не предоставляет требуемый libcrypto. Незашифрованная отправка запрещена.","This KOReader build lacks required libcrypto support. Unencrypted upload is disabled."));return title
 end
 local B=require("readerxbackup");local roots=B.roots(r.ui.libraryx or r.libraryx)
 local config=Cloud.load(roots)
 local function idle()
  if c.cloud_running or r.styles and r.styles.preview_active or r.sync_bridge and r.sync_bridge:isBusy() then
   info(c,"Сначала заверши синхронизацию и сохрани оформление.","Finish sync and save style changes first.");return false
  end
  return true
 end
 local function create(compact,password,key)
  if not idle() then return end
  -- Create the verified ZIP in the same UI tick as the final settings
  -- flush, as the existing local backup does. A forked snapshot races
  -- with parent timers and SQLite writes. Only encryption/network fork.
  local progress=require("ui/widget/infomessage"):new{text=t("Создаётся и проверяется локальный архив…","Creating and verifying the local archive…")}
  UI:show(progress);UI:forceRePaint()
  local good,path=pcall(function()
   if r.ui.saveSettings then r.ui:saveSettings()else UI:broadcastEvent(require("ui/event"):new("FlushSettings"))end
   G_reader_settings:flush()
   return B.create(roots,compact)
  end)
  UI:close(progress)
  if not good then return c:info(t("Не удалось создать локальный архив: ","Could not create the local archive: ")..tostring(path))end
  local name=path:match("([^/]+)$")
  M.run(c,v,Cloud,roots,function(work)
   return Cloud.upload(roots,config,password,key,name,work)
  end,function(n)
   c:info(t("Локальная и облачная копии готовы: ","Local and cloud backups ready: ")..n)
  end)
 end
 local function upload(name)
  if not idle()then return end
  M.auth(c,config,true,true,function(password,key)
   M.run(c,v,Cloud,roots,function(work)return Cloud.upload(roots,config,password,key,name,work)end,function(n)
    c:info(t("Зашифрованный архив отправлен и проверен: ","Encrypted archive uploaded and verified: ")..n)
   end)
  end)
 end
 if route=="cloud_backups" then
  note("cloud_scope",t("Шифрование до отправки","Encrypted before upload"),t("AES-256-GCM. Пароли вводятся при каждой операции и не сохраняются. Без пароля шифрования облачный архив не восстановить.","AES-256-GCM. Passwords are entered for each operation and not saved. Recovery requires the encryption password."))
  action("cloud_config",t("Настроить WebDAV","Configure WebDAV"),function()M.configure(c,v,B,Cloud,roots,config)end,config and config.url or t("Не настроено","Not configured"))
  if config then
   section(t("СОЗДАНИЕ","CREATE"))
   action("cloud_compact",t("Создать облачную копию настроек","Create cloud settings backup"),function()
    M.auth(c,config,true,true,function(password,key)create(true,password,key)end)
   end,t("Локальная копия + зашифрованная выгрузка","Local backup + encrypted upload"))
   action("cloud_full",t("Создать полный облачный бэкап","Create full cloud backup"),function()
    M.auth(c,config,true,true,function(password,key)create(false,password,key)end)
   end,t("Настройки, шрифты, плагины, данные чтения; без книг","Settings, fonts, plugins, reading data; no books"))
   nav("cloud_local",t("Отправить существующий архив","Upload an existing archive"),"cloud_local")
   section(t("ВОССТАНОВЛЕНИЕ","RESTORE"))
   action("cloud_browse",t("Открыть облачные архивы","Browse cloud archives"),function()
    M.auth(c,config,false,false,function(password)
     M.run(c,v,Cloud,roots,function()return Cloud.list(config,password)end,function(rows)v:push("cloud_remote",{names=rows,url=config.url})end)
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
   action("cloud_upload:"..i,name,function()upload(name)end,name:match("^settings%-") and t("Компактный","Compact") or t("Полный","Full"))
  end
 elseif route=="cloud_remote" then
  title=t("Облачные архивы","Cloud archives")
  if a.url~=config.url then note("cloud_changed",t("Адрес изменился; открой список заново","Address changed; reopen the list"));return title end
  if #a.names==0 then note("empty",t("Нет облачных архивов","No cloud archives"))end
  for i,name in ipairs(a.names)do
   action("cloud_download:"..i,name,function()
    if not idle()then return end
    M.auth(c,config,true,false,function(password,key)
     M.run(c,v,Cloud,roots,function(work)return Cloud.download(roots,config,password,key,name,work)end,function(n)
      v:push("full_restore",{name=n,compact=n:match("^settings%-")~=nil})
     end)
    end)
   end,name:match("^settings%-") and t("Компактный · скачать и восстановить","Compact · download and restore") or t("Полный · скачать и восстановить","Full · download and restore"))
  end
 end
 return title
end
return M
