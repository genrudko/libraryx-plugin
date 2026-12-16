-- Local-only bounded journal and pre-sync checkpoints. Never sends a request.
local M={KEY="readerx_sync_journal_v1",HISTORY_MAX=120,CHECKPOINT_MAX=32}
local J={};J.__index=J
local function call(o,k,...)
 if o and type(o[k])=="function" then local ok,a,b=pcall(o[k],o,...);if ok then return a,b end end
end
local function percent(v)
 v=tonumber(v);return v and v==v and v>=0 and v<=1 and v or nil
end
local function label(s)
 if type(s)~="string" then return "" end
 return s:gsub("[%c]"," "):sub(1,128)
end
local function model(raw)
 local out={version=1,history={},checkpoints={}}
 if type(raw)~="table" or raw.version~=1 then return out end
 for _,e in ipairs(type(raw.history)=="table" and raw.history or {}) do
  if type(e)=="table" and type(e.key)=="string" and #e.key==64 and type(e.ts)=="number"
   and ({sent=true,received=true,empty=true,error=true,applied=true,restored=true})[e.state] then
   out.history[#out.history+1]={key=e.key,ts=e.ts,state=e.state,server=label(e.server),percent=percent(e.percent),http=tonumber(e.http)}
  end
  if #out.history>=M.HISTORY_MAX then break end
 end
 for _,e in ipairs(type(raw.checkpoints)=="table" and raw.checkpoints or {}) do
  if type(e)=="table" and type(e.key)=="string" and #e.key==64 and type(e.ts)=="number" and type(e.id)=="string"
   and (e.state=="pending" or e.state=="applied") and type(e.location)=="table" then
   local l=e.location;local location
   if l.kind=="xpointer" and type(l.value)=="string" and #l.value<=16384 and #l.value>0 then location={kind=l.kind,value=l.value}
   elseif l.kind=="page" and type(l.value)=="number" and l.value>0 and l.value==math.floor(l.value) then location={kind=l.kind,value=l.value} end
   if location then out.checkpoints[#out.checkpoints+1]={id=e.id,key=e.key,ts=e.ts,state=e.state,location=location,percent=percent(e.percent)} end
  end
  if #out.checkpoints>=M.CHECKPOINT_MAX then break end
 end
 return out
end
M.normalize=model
local function insert(t,e,max) table.insert(t,1,e);while #t>max do table.remove(t) end end
function M.load() return model(G_reader_settings:readSetting(M.KEY)) end
function M.save(data)
 G_reader_settings:saveSetting(M.KEY,model(data));G_reader_settings:flush()
end
function M.identity(owner)
 local d=owner.ui and owner.ui.document;local path=d and d.file
 if type(path)~="string" then return nil end
 local attr=require("libs/libkoreader-lfs").attributes(path)
 if not attr or attr.mode~="file" then return nil end
 local hash=require("util").partialMD5(path)
 local device=G_reader_settings:readSetting("device_id")
 if type(hash)~="string" or type(device)~="string" then return nil end
 return require("ffi/sha2").sha256(table.concat({device,path,tostring(attr.size),tostring(attr.modification),hash,tostring(d.provider)},"\0"))
end
function M.location(owner,original)
 local ui=owner.ui;local doc=ui and ui.document
 if not doc then return end
 if doc.info and doc.info.has_pages then
  local p=original and original[1] and original[1].page or (ui.paging and ui.paging.current_page)
  p=tonumber(p)
  if p and p>=1 and p==math.floor(p) and p<=(call(doc,"getPageCount") or 0) then return {kind="page",value=p} end
 else
  local xp=original and original.xpointer or call(ui.rolling,"getBookLocation")
  if type(xp)=="string" and #xp>0 and #xp<=16384 and call(doc,"isXPointerInDocument",xp)==true then return {kind="xpointer",value=xp} end
 end
end
local function equal(a,b) return a and b and a.kind==b.kind and a.value==b.value end
function J:key(recheck)
 if not self.cached_key or recheck then self.cached_key=M.identity(self.owner) end
 return self.cached_key
end
function J:record(state,server,pct,http)
 local key=self:key()
 if not key then return end
 local a=M.load()
 insert(a.history,{key=key,ts=os.time(),state=state,server=label(server),percent=percent(pct),http=tonumber(http)},M.HISTORY_MAX)
 M.save(a)
end
function J:result(token,state,status,body)
 local server=call(self.owner.store,"getServer",token.server)
 local pct=token.percentage
 if state=="received" then
  local data=body
  if type(data)=="string" then local ok,v=pcall(require("json").decode,data);data=ok and v or nil end
  if type(data)=="table" then pct=data.percentage end
 end
 local ok=pcall(self.record,self,state,server and server.name or "",pct,status)
 if not ok then self.storage_error=true end
end
function J:begin(location,pct)
 local key=self:key(true)
 if not key or not location then return nil end
 local id=require("readerxdevice").newId()
 local a=M.load()
 insert(a.checkpoints,{key=key,id=id,ts=os.time(),state="pending",location=location,percent=percent(pct)},M.CHECKPOINT_MAX)
 M.save(a);return id
end
function J:complete(id)
 if not id then return end
 local a=M.load();local current=M.location(self.owner)
 for i,c in ipairs(a.checkpoints) do if c.id==id then
  if current and not equal(current,c.location) then
   c.state="applied"
   M.save(a)
   local _,pct=call(self.owner,"getCurrentProgress");self:record("applied","",pct)
  elseif current then table.remove(a.checkpoints,i);M.save(a) end
  return
 end end
end
function J:history()
 local key=self:key();local out={}
 if key then for _,e in ipairs(M.load().history) do if e.key==key then out[#out+1]=e end end end
 return out
end
function J:checkpoints()
 local key=self:key();local out={};local current=M.location(self.owner)
 if key then for _,e in ipairs(M.load().checkpoints) do if e.key==key and not equal(current,e.location) then out[#out+1]=e end end end
 return out
end
function J:restore(id,done)
 if self.closed or self.owner.preview then return false end
 local key=self:key(true);local found
 for _,e in ipairs(M.load().checkpoints) do if e.key==key and e.id==id then found=e;break end end
 if not found then return false end
 local doc=self.owner.ui.document;local loc=found.location
 local E=require("ui/event")
 if loc.kind=="xpointer" then
  if call(doc,"isXPointerInDocument",loc.value)~=true then return false end
  self.owner:restoreBookLocation({xpointer=loc.value})
 elseif loc.kind=="page" then
  if not doc.info.has_pages or loc.value>(call(doc,"getPageCount") or 0) then return false end
  self.owner.ui:handleEvent(E:new("GotoPage",loc.value))
 else return false end
 require("ui/uimanager"):nextTick(function()
  if self.closed then return end
  local ok=equal(M.location(self.owner),loc)
  if ok then
   local a=M.load()
   for i,e in ipairs(a.checkpoints) do if e.id==id then table.remove(a.checkpoints,i);break end end
   M.save(a);local _,pct=call(self.owner,"getCurrentProgress");self:record("restored","",pct)
  end
  if done then done(ok) end
 end)
 return true
end
function J:close()
 self.closed=true
 for i=#self.hooks,1,-1 do local h=self.hooks[i];if self.owner[h.name]==h.wrapper then self.owner[h.name]=h.raw end end
 self.hooks={}
end
function M.attach(owner)
 if not owner or not owner.ui or not owner.ui.document then return nil end
 local j=setmetatable({owner=owner,hooks={}},J)
 local function wrap(name,preview)
  local old=owner[name];if type(old)~="function" then return end
  local h={name=name,raw=rawget(owner,name)}
  h.wrapper=function(o,...)
   local checkpoint
   local ready=preview and o.preview or not preview and not o.preview
   if ready then
    local ok,id=pcall(function()
     local _,pct=call(o,"getCurrentProgress")
     local loc=M.location(o,preview and o.preview.original_location or nil)
     if preview then pct=o.preview.original_percentage end
     return j:begin(loc,pct)
    end)
    if ok then checkpoint=id else j.storage_error=true end
   end
   local result={old(o,...)}
   if checkpoint then require("ui/uimanager"):nextTick(function()
    if not j.closed then local ok=pcall(j.complete,j,checkpoint);if not ok then j.storage_error=true end end
   end) end
   return unpack(result)
  end
  owner[name]=h.wrapper;j.hooks[#j.hooks+1]=h
 end
 wrap("applyRemotePosition",false)
 wrap("acceptPreviewLocalOnly",true)
 wrap("acceptPreviewAndSyncAll",true)
 return j
end
return M
