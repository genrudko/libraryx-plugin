-- Native Dispatcher profiles and explicitly sequenced ReaderX actions.
-- No free-form Lua, shell, or event names from imported settings.
local M={NATIVE_KEY="readerx_native_slots_v1",MACRO_KEY="readerx_macros_v1"}
local steps={
 {"font_plus","Увеличить шрифт","Increase font"},
 {"font_minus","Уменьшить шрифт","Decrease font"},
 {"hide_bars","Скрыть колонтитулы","Hide bars"},
 {"show_bars","Показать колонтитулы","Show bars"},
 {"night_on","Ночной режим","Night mode on"},
 {"night_off","Дневной режим","Night mode off"},
 {"mode_normal","Обычный режим","Normal reading mode"},
 {"mode_night","Ночной профиль","Night reading mode"},
 {"mode_immersive","Режим без отвлечений","Immersive reading mode"},
 {"mode_energy","Экономный режим","Energy-saving reading mode"},
 {"light_on","Включить подсветку","Turn on frontlight"},
 {"energy_push","Отправить позицию и выключить Wi-Fi","Push and turn Wi-Fi off"},
 {"sleep","Сон","Sleep"},
 {"recent","Последние книги","Recent books"},
 {"library","Библиотека","Library"},
}
M.steps=steps
local valid={};for _,s in ipairs(steps) do valid[s[1]]=true end
local terminal={sleep=true,recent=true,library=true}
local function tr(a,b) return tostring(G_reader_settings:readSetting("language","en")):lower():sub(1,2)=="ru" and a or b end
function M.stepLabel(id) for _,s in ipairs(steps) do if s[1]==id then return tr(s[2],s[3]) end end;return id end
function M.nativeSlots()
 local raw=G_reader_settings:readSetting(M.NATIVE_KEY,{})
 local out={}
 for i=1,4 do local name=type(raw)=="table" and raw[i];out[i]=type(name)=="string" and #name<=256 and name or "" end
 return out
end
function M.setNative(i,name)
 if i<1 or i>4 or type(name)~="string" or #name>256 then return false end
 local all=M.nativeSlots();all[i]=name;G_reader_settings:saveSetting(M.NATIVE_KEY,all);G_reader_settings:flush();return true
end
function M.nativeChoices(r)
 local p=r.ui.profiles;local out={}
 if p and p.data then for k,v in pairs(p.data) do
  if type(k)=="string" and #k<=256 and type(v)=="table" then out[#out+1]={key=k,label=k} end
 end end
 table.sort(out,function(a,b)return a.key<b.key end)
 return out
end
function M.nativeAvailable(r,i)
 local name=M.nativeSlots()[i];local p=r and r.ui and r.ui.profiles
 return p and p.data and p.data[name]~=nil and name~=""
end
function M.runNative(r,i)
 if not M.nativeAvailable(r,i) then return false end
 local p=r.ui.profiles;local name=M.nativeSlots()[i];local d=require("dispatcher")
 local actions=p.data[name];local ok,list=pcall(d.getDisplayList,actions)
 if not ok or not list or #list==0 then return false end
 -- Single registered action executes directly; multiple actions use the
 -- native interactive menu, NOT a pretend completion-aware sequence.
 if #list==1 then
  local key=list[1].key
  if type(key)~="string" or key:match("^profile_exec_") then return false end
  d:execute({[key]=actions[key]},{qm_show=false})
 else p:onProfileExecute(name,{qm_show=true}) end
 return true
end
function M.normalizeSteps(raw)
 if type(raw)~="table" then return {} end
 local out={}
 for i=1,math.min(#raw,6) do
  local id=raw[i]
  if valid[id] then out[#out+1]=id;if terminal[id] then break end end
 end
 return out
end
function M.macros()
 local raw=G_reader_settings:readSetting(M.MACRO_KEY,{})
 local out={}
 for i=1,4 do
  local p=type(raw)=="table" and raw[i] or nil
  out[i]={name=type(p)=="table" and require("readerxdevice").normalize(p.name) or nil,steps=M.normalizeSteps(type(p)=="table" and p.steps or nil)}
 end
 return out
end
function M.setMacro(i,p)
 if i<1 or i>4 or type(p)~="table" then return false end
 local all=M.macros();all[i]={name=require("readerxdevice").normalize(p.name),steps=M.normalizeSteps(p.steps)}
 G_reader_settings:saveSetting(M.MACRO_KEY,all);G_reader_settings:flush();return true
end
function M.label(r,id)
 local n=tonumber(id:match("^native_slot_(%d)$"))
 if n then local name=M.nativeSlots()[n];return tr("Действие ","Action ")..n..(name~="" and ": "..name or "") end
 n=tonumber(id:match("^macro_(%d)$"))
 if n then local p=M.macros()[n];return tr("Цепочка ","Sequence ")..n..(p.name and ": "..p.name or "") end
end
function M.canRunMacro(r,i)
 return r and not r.closed and not r.macro_running and #M.macros()[i].steps>0
end
function M.runMacro(r,i)
 if not M.canRunMacro(r,i) then return false end
 local UI=require("ui/uimanager");local E=require("ui/event");local D=require("device")
 local Info=require("ui/widget/infomessage")
 local p=M.macros()[i];local token={};r.macro_running=token
 local n=0
 local function stop(reason)
  if r.macro_running~=token then return end;r.macro_running=nil
  if reason and not r.closed and not r.suspended then UI:show(Info:new{text=tr("Цепочка остановлена: ","Sequence stopped: ")..M.stepLabel(reason)}) end
 end
 local nextStep
 local function runStep()
  if r.macro_running~=token or r.closed or r.suspended or not r.ui.document then stop();return end
  n=n+1;local id=p.steps[n];if not id then stop();return end
  local function advance() UI:nextTick(nextStep) end
  if id=="energy_push" then
   if not r:canEnergySync() then stop(id);return end
   local started
   local done=function(ok) if ok then advance() else stop(id) end end
   if r.android_bridge then started=r.sync_control:androidEnergy("push",done)
   else started=r.sync_control:energyPush(r.energy_sync_mode=="quiet" and "manual_quiet" or nil,"push",done) end
   if not started then stop(id) end
   return
  end
  if id=="font_plus" or id=="font_minus" then
   local f=r.ui.font and r.ui.font.configurable
   if not f then stop(id);return end
   local v=math.max(12,math.min(255,f.font_size+(id=="font_plus" and 1 or -1)))
   r.ui:handleEvent(E:new("SetFontSize",v))
  elseif id=="hide_bars" then
   local b=require("readerxbars").normalize(r.bars);b.header=false;b.ruler=false;b.status=false;r:setBars(b)
  elseif id=="show_bars" then r:setBars(nil)
  elseif id:match("^mode_") then
   local modes=require("readerxmodes");if not modes.apply(r,modes.preset(id:sub(6),r)) then stop(id);return end
  elseif id=="night_on" or id=="night_off" then UI:sendEvent(E:new("SetNightMode",id=="night_on"))
  elseif id=="light_on" then
   if not D:hasFrontlight() then stop(id);return end
   local power=D:getPowerDevice()
   if power:isFrontlightOff() then UI:sendEvent(E:new("SetFlIntensity",math.max(1,math.floor(power.fl_max*.15)))) end
  elseif id=="sleep" then
   if not D:canSuspend() then stop(id);return end
   stop();UI:sendEvent(E:new("RequestSuspend"));return
  elseif id=="recent" then stop();r.ui:handleEvent(E:new("ShowHist"));return
  elseif id=="library" then stop();if r.zones then r.zones:_openLibrary() else r.ui:handleEvent(E:new("Home")) end;return
  else stop(id);return end
  advance()
 end
 nextStep=function()local ok=pcall(runStep);if not ok then stop(p.steps[n] or "error") end end
 nextStep();return true
end
return M
