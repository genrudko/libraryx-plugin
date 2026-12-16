-- Instance-local observer and explicit push completion for Deluxe-Sync 0.2.0.7.
-- All transfers, payloads, authentication, retries and queue policy belong
-- to Deluxe-Sync. ReaderX never constructs a second protocol client.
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
    self.identity_error=nil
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
    if t.operation and t.kind=="pull" then
        local op=t.operation
        op.pull_states=op.pull_states or {}
        local previous=op.pull_states[t.server]
        local rank={received=3,empty=2,error=1}
        if not previous or rank[result]>rank[previous.state] then
            op.pull_states[t.server]={id=t.id,state=result,progress=t.progress,document=t.document}
        end
    end
    local prev=self.last[t.server]
    -- A late response cannot overwrite a more recent request's outcome.
    if not prev or t.id>=prev.id then
        self.last[t.server]={id=t.id,state=result,progress=t.progress,document=t.document}
    end
    if t.kind=="push" and result=="sent" then
        local sent=self.sent[t.server]
        if not sent or t.id>=sent.id then
            self.sent[t.server]={id=t.id,state=result,progress=t.progress,document=t.document}
        end
    end
    if self.onResult then pcall(self.onResult,t,result,status,body) end
    self:changed()
end
-- Scope quiet behavior to the native callbacks of this operation, never
-- to the entire asynchronous wait. Keep native queue and conflict policies.
function Bridge:runOperationCallback(op,callback,...)
    local owner=self.owner
    local has_ui,ui=pcall(require,"ui/uimanager")
    local raw_notice=rawget(owner,"scheduleClientNoticesRefresh")
    local raw_queue=rawget(owner,"queueForServer")
    local notice,queue=owner.scheduleClientNoticesRefresh,owner.queueForServer
    if op.quiet and type(notice)=="function" then
        owner.scheduleClientNoticesRefresh=function() end
    end
    if op.quiet and type(queue)=="function" and has_ui then
        owner.queueForServer=function(o,...)
            local show,raw=ui.show,rawget(ui,"show")
            -- Native queueForServer's only popup is auto-disable warning.
            ui.show=function(manager,widget,...)
                if widget and widget.text then
                    local has_log,log=pcall(require,"logger")
                    if has_log then log.warn("ReaderX quiet sync:",widget.text) end
                    return
                end
                return show(manager,widget,...)
            end
            local good,result=pcall(queue,o,...)
            ui.show=raw
            if not good then error(result,0) end
            return result
        end
    end
    local raw_next
    if op.kind=="pull" and has_ui and not op.farthest then
        raw_next=rawget(ui,"nextTick")
        local nextTick=ui.nextTick
        ui.nextTick=function(manager,fn,...)
            -- Native pullAll defers its result processing by one UI tick.
            -- Suppress just its result display on quiet pulls, retaining
            -- the native resolver and never modifying user preferences.
            return nextTick(manager,function(...)
                local raw_show=rawget(owner,"showPullResults")
                local raw_auto=rawget(owner,"handleAutomaticPull")
                if op.cancelled or self.closed then
                    owner.showPullResults=function() end
                    owner.handleAutomaticPull=function() end
                elseif op.quiet then
                    owner.showPullResults=function(_,results)
                        self.deferred_pull=results
                        self:changed()
                    end
                end
                local good,result=pcall(fn,...)
                owner.showPullResults=raw_show
                owner.handleAutomaticPull=raw_auto
                if not good then error(result,0) end
                return result
            end,...)
        end
    end
    local good,result=pcall(callback,...)
    if op.kind=="pull" and has_ui and not op.farthest then ui.nextTick=raw_next end
    if op.quiet and type(notice)=="function" then owner.scheduleClientNoticesRefresh=raw_notice end
    if op.quiet and type(queue)=="function" and has_ui then owner.queueForServer=raw_queue end
    return good,result
end
function Bridge:showDeferredPull()
    if self.closed or not self.deferred_pull then return false end
    local results=self.deferred_pull
    self.deferred_pull=nil
    self.owner:showPullResults(results)
    self:changed()
    return true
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
                if push and type(value)=="table" then token.percentage=value.percentage end
                local op=me.capture
                if op and op.kind~=(push and "push" or "pull") then op=nil end
                if op and op.expected[server.id] then op.pending=op.pending+1;token.operation=op
                else op=nil end
                return original(c,username,userkey,value,function(ok,status,body,...)
                    pcall(me.finish,me,token,ok,status,body)
                    if not op then return callback(ok,status,body,...) end
                    if op.finished then
                        local good,result=me:runOperationCallback(op,callback,ok,status,body,...)
                        if not good then error(result,0) end
                        return result
                    end
                    -- The native callback may start a metadata-free retry.
                    -- Attribute that retry to the same operation before testing completion.
                    local prior=me.capture
                    me.capture=op
                    local good,result=me:runOperationCallback(op,callback,ok,status,body,...)
                    me.capture=prior
                    op.results[server.id]=good and ok and (status==200 or status==202) and true or false
                    -- Synchronous nested fallback may already have succeeded.
                    if op.successes[server.id] then op.results[server.id]=true end
                    if op.results[server.id] then op.successes[server.id]=true end
                    op.pending=op.pending-1
                    me:completePush(op)
                    if not good then error(result,0) end
                    return result
                end,...)
            end
        end
    end
    return client
end
function Bridge:allSent(progress)
    local servers=call(self.owner.store,"getEnabledServers") or {}
    if progress==nil or #servers==0 then return false end
    for _,server in ipairs(servers) do
        local sent=self.sent[server.id]
        if not sent or not self:matches(server,sent.document) or tostring(sent.progress)~=tostring(progress) then return false end
    end
    return true
end
function Bridge:isBusy()
    self:state() -- expire stale passive observations
    return self.operation~=nil or next(self.pending)~=nil
end
function Bridge:completePush(op,reason)
    if op.finished or (not reason and (not op.launched or op.pending>0 or op.waiting)) then return end
    op.finished=true
    op.cancelled=reason~=nil
    if op.cancelled and op.kind=="pull" and op.pull_status and self.owner.pull_status==op.pull_status then
        local good,ui=pcall(require,"ui/uimanager")
        if good then ui:close(op.pull_status) end
        self.owner.pull_status=nil
    end
    if self.operation==op then self.operation=nil end
    if op.kind=="pull" and op.pull_states then
        for id,state in pairs(op.pull_states) do
            local last=self.last[id]
            if last then state.id=math.max(last.id,state.id) end
            self.last[id]=state
        end
    end
    local ok,total=0,0
    for id in pairs(op.expected) do total=total+1;if op.results[id] then ok=ok+1 end end
    pcall(op.done,not reason and total>0 and ok==total,ok,total,reason)
end
function Bridge:push(done,quiet)
    if self.closed or self:isBusy() or call(self.owner,"canManualSync")~=true
        or type(self.owner.pushAll)~="function" then return false end
    local op={expected={},results={},successes={},pending=0,done=done,kind="push",quiet=quiet}
    for _,server in ipairs(call(self.owner.store,"getEnabledServers") or {}) do op.expected[server.id]=true end
    if next(op.expected)==nil then return false end
    self.operation=op
    self.capture=op
    local good=pcall(self.owner.pushAll,self.owner,false)
    self.capture=nil
    op.launched=true
    self:completePush(op,not good and "push_error" or nil)
    return true
end
function Bridge:pull(done,quiet)
    if self.closed or self:isBusy() or self.owner.auto_pull_in_flight
        or call(self.owner,"canManualSync")~=true or type(self.owner.pullAll)~="function" then return false end
    if quiet and type(self.owner.readerXQuietPull)~="function" then return false end
    local op={expected={},results={},successes={},pending=0,done=done,kind="pull",quiet=quiet,farthest=quiet,waiting=quiet}
    for _,server in ipairs(call(self.owner.store,"getEnabledServers") or {}) do op.expected[server.id]=true end
    if next(op.expected)==nil then return false end
    self.deferred_pull=nil
    self.last_quiet_pull=nil
    self.operation=op;self.capture=op
    local good
    if quiet then
        local doc=self.owner.ui and self.owner.ui.document
        good=pcall(self.owner.readerXQuietPull,self.owner,function(results)
            if self.closed or op.cancelled or op.finished then return end
            local ok,state=pcall(function()
                if not doc or self.owner.ui.document~=doc or self.owner.preview then return "unavailable" end
                local any=false;for _,r in ipairs(results) do if r.ok then any=true end end
                if not any then return "no_remote" end
                return require("readerxfarthest").apply(self.owner,results)
            end)
            self.last_quiet_pull=ok and state or "not_applied"
            op.waiting=false
            local failed=self.last_quiet_pull=="unavailable" or self.last_quiet_pull=="no_valid_position" or self.last_quiet_pull=="not_applied"
            if failed then self.identity_error=true end
            self:changed()
            self:completePush(op,failed and "pull_apply_error" or nil)
        end)
    else
        good=pcall(self.owner.pullAll,self.owner,true)
        op.pull_status=self.owner.pull_status
    end
    self.capture=nil;op.launched=true
    self:completePush(op,not good and "pull_error" or nil)
    return true
end
function Bridge:cancelPush(reason)
    if self.operation then self:completePush(self.operation,reason or "cancelled") end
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
            if self.onResult then pcall(self.onResult,t,"error",nil,nil) end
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
    if self.identity_error then return "error" end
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
    self:cancelPush("closed")
    self.closed=true
    if self.owner.newClient==self.wrapper then self.owner.newClient=self.raw end
    self.pending={};self.last={};self.sent={}
end
function M.attach(owner,notify,opts)
    if not owner or owner.PLUGIN_VERSION~="0.2.0.7" or type(owner.newClient)~="function" then return nil end
    opts=opts or {}
    local b=setmetatable({owner=owner,notify=notify,raw=rawget(owner,"newClient"),
        now=opts.now or os.time,decode=opts.decode or require("json").decode,onResult=opts.onResult,pending={},last={},sent={},seq=0},Bridge)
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
