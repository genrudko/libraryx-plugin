-- Passive, instance-local observer for Deluxe-Sync 0.2.0.7.
-- It does not send requests, inspect credentials, change callbacks' results,
-- select positions, modify queue data or save any sync state to disk.
local M={}
local Bridge={}
Bridge.__index=Bridge
local function call(o,k,...)
    if o and type(o[k])=="function" then
        local ok,a,b=pcall(o[k],o,...)
        if ok then return a,b end
    end
end
function M.find(ui)
    local p=ui and (ui["deluxe-sync"] or ui.progresssyncdeluxe)
    return p and p.store and not p.init_error and p or nil
end
-- KOReader 2026.07 wraps plugin event handlers in callable sandbox tables.
local function callable(v)
    local mt=type(v)=="table" and getmetatable(v)
    return type(v)=="function" or (type(mt)=="table" and type(mt.__call)=="function")
end
function M.available(ui,action)
    local p=M.find(ui)
    if not p then return false end
    if action=="deluxe_auto" then return callable(p.onDeluxeSyncToggleAutoSync) end
    return callable(p[action=="deluxe_push" and "onDeluxeSyncPushProgress" or "onDeluxeSyncPullProgress"])
        and call(p,"canManualSync")==true
end
function Bridge:matches(server,doc)
    if not server or not server.id or type(doc)~="string" then return false end
    if doc==call(self.owner,"getServerDocumentDigest",server) then return true end
    local canonical=call(self.owner,"getDocumentDigest")
    for _,a in ipairs(call(self.owner.store,"getAliases",canonical) or {}) do
        if a.server_id==server.id and a.remote_document==doc then return true end
    end
    return false
end
function Bridge:changed()
    if not self.closed then pcall(self.notify) end
end
function Bridge:start(server,doc,kind,progress)
    if self.closed or not self:matches(server,doc) then return end
    self.seq=self.seq+1
    local t={id=self.seq,server=server.id,document=doc,kind=kind,progress=progress,started=self.now()}
    self.pending[t.id]=t;self:changed()
    return t
end
function Bridge:finish(t,ok,status,body)
    if self.closed or not t or not self.pending[t.id] then return end
    self.pending[t.id]=nil
    local result="error"
    if ok and t.kind=="push" and (status==200 or status==202) then result="sent"
    elseif ok and t.kind=="pull" and status==200 then
        local data=body
        if type(data)=="string" then
            local good,value=pcall(self.decode,data)
            data=good and value or nil
        end
        if type(data)=="table" then
            result=(data.progress~=nil or data.percentage~=nil or data.timestamp~=nil) and "received" or "empty"
        end
    end
    local prev=self.last[t.server]
    -- A late response cannot overwrite a more recent request's outcome.
    if not prev or t.id>=prev.id then
        self.last[t.server]={id=t.id,state=result,progress=t.progress,document=t.document}
    end
    self:changed()
end
function Bridge:wrapClient(client,server)
    if type(client)~="table" then return client end
    local me=self
    for _,method in ipairs{"updateProgress","getProgress"} do
        local original=client[method]
        if type(original)=="function" then
            local push=method=="updateProgress"
            client[method]=function(c,username,userkey,value,callback,...)
                if type(callback)~="function" or me.closed then
                    return original(c,username,userkey,value,callback,...)
                end
                local doc=push and type(value)=="table" and value.document or (not push and value or nil)
                local progress=push and type(value)=="table" and value.progress or nil
                local good,token=pcall(me.start,me,server,doc,push and "push" or "pull",progress)
                if not good or not token then return original(c,username,userkey,value,callback,...) end
                return original(c,username,userkey,value,function(ok,status,body,...)
                    pcall(me.finish,me,token,ok,status,body)
                    return callback(ok,status,body,...)
                end,...)
            end
        end
    end
    return client
end
function Bridge:state()
    if self.closed then return "idle" end
    local enabled=call(self.owner.store,"getEnabledServers") or {}
    if #enabled==0 then return "idle" end
    local ids={};for _,s in ipairs(enabled) do ids[s.id]=s end
    for id,t in pairs(self.pending) do
        if self.now()-t.started>150 then
            self.pending[id]=nil
            local prev=self.last[t.server]
            if not prev or t.id>=prev.id then self.last[t.server]={id=t.id,state="error",document=t.document} end
        end
    end
    for _,t in pairs(self.pending) do
        if ids[t.server] and self:matches(ids[t.server],t.document) then return "busy" end
    end
    local queued=false
    for _,q in ipairs(call(self.owner.queue,"list") or {}) do
        if ids[q.server_id] and self:matches(ids[q.server_id],q.document) then
            if q.retry_blocked or q.auto_retry_exhausted then return "error" end
            queued=true
        end
    end
    if queued then return "queued" end
    local current=call(self.owner,"getCurrentProgress")
    local counts={}
    for _,s in ipairs(enabled) do
        local prev=self.last[s.id]
        local state=prev and self:matches(s,prev.document) and prev.state or "idle"
        if state=="sent" and (current==nil or tostring(current)~=tostring(prev.progress)) then state="dirty" end
        counts[state]=(counts[state] or 0)+1
    end
    if counts.error then return "error" end
    if counts.dirty then return "dirty" end
    for _,s in ipairs{"sent","received","empty","idle"} do
        if counts[s]==#enabled then return s end
    end
    return "partial"
end
function Bridge:close()
    self.closed=true
    if self.owner.newClient==self.wrapper then self.owner.newClient=self.raw end
    self.pending={};self.last={}
end
function M.attach(owner,notify,opts)
    if not owner or owner.PLUGIN_VERSION~="0.2.0.7" or type(owner.newClient)~="function" then return nil end
    opts=opts or {}
    local b=setmetatable({owner=owner,notify=notify,raw=rawget(owner,"newClient"),
        now=opts.now or os.time,decode=opts.decode or require("json").decode,pending={},last={},seq=0},Bridge)
    local original=owner.newClient
    b.wrapper=function(o,server,...)
        local client=original(o,server,...)
        if b.closed then return client end
        local ok,c=pcall(b.wrapClient,b,client,server)
        return ok and c or client
    end
    owner.newClient=b.wrapper
    return b
end
return M
