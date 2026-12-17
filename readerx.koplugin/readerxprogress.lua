-- Shared native progress panel. Known totals use real byte counts; unknown
-- totals show an empty bar and processed bytes, never fabricated percentages.
local UI=require("ui/uimanager")
local TrapWidget=require("ui/widget/trapwidget")
local Screen=require("device").screen
local Font=require("ui/font")
local Text=require("ui/widget/textwidget")
local Group=require("ui/widget/verticalgroup")
local Span=require("ui/widget/verticalspan")
local Frame=require("ui/widget/container/framecontainer")
local Center=require("ui/widget/container/centercontainer")
local Bar=require("ui/widget/progresswidget")
local BB=require("ffi/blitbuffer")
local Size=require("ui/size")
local M={}
local labels={
 startup={"Подготовка","Preparing"},
 ["update download"]={"Скачивание обновления","Downloading update"},
 ["update check github"]={"Проверка: GitHub","Checking: GitHub"},
 ["update check vps"]={"Проверка: VigilaNTe","Checking: VigilaNTe"},
 ["update download github"]={"Скачивание: GitHub","Downloading: GitHub"},
 ["update download vps"]={"Скачивание: VigilaNTe","Downloading: VigilaNTe"},
 ["update extract"]={"Распаковка обновления","Extracting update"},
 ["worker startup"]={"Запуск фоновой операции","Starting background operation"},
 scan={"Поиск и чтение файлов","Scanning and reading files"},
 compress={"Создание ZIP-архива","Creating ZIP archive"},
 inspect={"Проверка ZIP-архива","Verifying ZIP archive"},
 extract={"Распаковка и проверка","Extracting and verifying"},
 save={"Сохранение на устройстве","Saving on device"},
 encrypt={"Шифрование архива","Encrypting archive"},
 decrypt={"Расшифровка архива","Decrypting archive"},
 hash={"Расчёт контрольной суммы","Calculating checksum"},
 ["upload PUT"]={"Отправка на сервер","Uploading to server"},
 ["upload response"]={"Ожидание ответа сервера","Waiting for server response"},
 ["verify GET"]={"Проверка копии на сервере","Verifying server copy"},
 ["publish MOVE"]={"Публикация облачной копии","Publishing cloud backup"},
 ["download GET"]={"Скачивание с сервера","Downloading from server"},
 ["list PROPFIND"]={"Запрос к WebDAV","Requesting WebDAV"},
 done={"Получение результата","Receiving result"},
}
local Dialog=TrapWidget:extend{modal=true}
function Dialog:init()
    TrapWidget.init(self)
    self.invisible=false
    local width=math.floor(Screen:getWidth()*0.76)
    local function text(value,face)
        return Text:new{text=value,face=Font:getFace(face),max_width=width}
    end
    local function space()return Span:new{width=0,height=Screen:scaleBySize(9)}end
    self.heading=text(self.title,"infofont")
    self.phase=text(" ","infofont")
    self.detail=text(" ","smallinfofont")
    self.files=text(" ","smallinfofont")
    self.hint=text(self.cancellable and self.translate("Нажми для отмены","Tap to cancel") or
        self.translate("Не закрывай KOReader","Keep KOReader open"),"smallinfofont")
    self.bar=Bar:new{width=width,height=Screen:scaleBySize(13),percentage=0,fillcolor=BB.COLOR_BLACK}
    self.group=Group:new{align="center",self.heading,space(),self.phase,space(),self.bar,space(),self.detail,self.files,space(),self.hint}
    self.frame=Frame:new{background=BB.COLOR_WHITE,radius=Size.radius.window,padding=Size.padding.default,self.group}
    self[1]=Center:new{dimen=Screen:getSize(),self.frame}
end
function Dialog:_dismissAndResend()
    if self.cancellable then self.dismiss_callback() end
    return true
end
local function number(n)
    return type(n)=="number" and n>=0 and n<=2^40 and n==math.floor(n) and n or nil
end
local function volume(n)
    if n<1024*1024 then return string.format("%.0f KiB",n/1024)end
    return string.format("%.1f MiB",n/1048576)
end
function Dialog:update(phase,done,total,files,file_total)
    done,total,files,file_total=number(done),number(total),number(files),number(file_total)
    local ratio
    if done and total and total>0 and done<=total then ratio=done/total
    elseif files and file_total and file_total>0 and files<=file_total and total==0 then ratio=files/file_total end
    local tr=self.translate
    local label=labels[phase] or labels.startup
    local detail=tr("Выполняется…","In progress…")
    if ratio then
        detail=string.format("%d%%  ·  %s / %s",math.floor(ratio*100),volume(done or 0),volume(total or 0))
    elseif done then detail=volume(done).."  ·  "..tr("Всего пока неизвестно","Total not yet known")end
    local count=" "
    if files then count=tr("Файлов: ","Files: ")..files..(file_total and " / "..file_total or "")end
    local signature=phase..":"..detail..":"..count
    if signature==self.signature then return end
    -- E-ink: coalesce byte/file updates to once a second; show stage
    -- transitions and the last sample immediately.
    local now=os.time()
    if phase==self.current_phase and now==self.last_update and total==self.last_total and ratio~=1 then return end
    self.current_phase,self.last_update,self.last_total,self.signature=phase,now,total,signature
    self.phase:setText(tr(label[1],label[2]))
    self.detail:setText(detail)
    self.files:setText(count)
    self.bar.percentage=ratio or 0
    self.group:resetLayout()
    UI:setDirty(self,"ui",self.frame.dimen)
    UI:forceRePaint()
end
function M.open(c,cancellable,title)
    local tr=function(a,b)return c:t(a,b)end
    local dialog=Dialog:new{translate=tr,title=title or tr("Резервное копирование","Backup operation"),cancellable=cancellable}
    UI:show(dialog)
    dialog:update("startup")
    return dialog
end
function M.run(c,fn,title)
    local dialog=M.open(c,false,title)
    local function progress(...)
        -- A display problem must not corrupt a backup operation.
        local ok,err=pcall(dialog.update,dialog,...)
        if not ok and not dialog.progress_error then
            dialog.progress_error=true;require("logger").warn("ReaderX progress display",err)
        end
    end
    local ok,a,b,d,e=pcall(fn,progress)
    UI:close(dialog)
    return ok,a,b,d,e
end
function M.watch(c,Cloud,work,title)
    local dialog=M.open(c,true,title)
    local active=true
    local function tick()
        if not active then return end
        local ok,err=pcall(function()
            local p=Cloud.progress(work)
            dialog:update(p.phase,p.done,p.total,p.files,p.file_total)
        end)
        if not ok and not dialog.progress_error then
            dialog.progress_error=true;require("logger").warn("ReaderX progress polling",err)
        end
        if active then UI:scheduleIn(0.5,tick)end
    end
    UI:scheduleIn(0.5,tick)
    return dialog,function()
        active=false;UI:unschedule(tick);UI:close(dialog)
    end
end
return M
