-- Explicit radio session and optional online-only periodic progress pushes.
-- The client and its HTTP/queue/error semantics remain Deluxe-Sync's.
local Control={}
Control.__index=Control
function Control.new(opts)
    return setmetatable(opts,Control)
end
function Control:bridge()
    return self.reader.sync_bridge
end
function Control:ready()
    local b=self:bridge()
    return b and not b.closed and b.owner.ui and b.owner.ui.document
        and b.owner:canManualSync() and not b.owner.preview
end
function Control:position()
    local b=self:bridge()
    if not b or not b.owner.ui or not b.owner.ui.document then return nil end
    local ok,p=pcall(b.owner.getCurrentProgress,b.owner)
    if ok and p~=nil then return tostring(p) end
end
function Control:online()
    return (not self.device:hasWifiToggle() or self.network:isWifiOn())
        and self.network:isOnline()
end
function Control:stopTimer()
    if self.timer then self.ui:unschedule(self.timer);self.timer=nil end
end
function Control:arm()
    self:stopTimer()
    local minutes=self.reader.sync_interval
    if not minutes or minutes<=0 or self.reader.closed or self.reader.suspended then return end
    local me=self
    self.timer=function()
        me.timer=nil
        me:periodic()
        me:arm()
    end
    self.ui:scheduleIn(minutes*60,self.timer)
end
function Control:baseline()
    self.previous=self:position()
end
function Control:periodic()
    if self.reader.closed or self.reader.suspended or self.energy or not self:ready() then return false end
    local b=self:bridge()
    if not b.owner:canAutoSync() or not self:online() or b:isBusy() then return false end
    local p=self:position()
    if not p then return false end
    if not self.previous then self.previous=p;return false end
    if p==self.previous then return false end
    if b:allSent(p) then self.previous=p;return false end
    return self:push(function(ok)
        if ok then self.previous=p end
    end)
end
function Control:push(done)
    local b=self:bridge()
    if not b or b:isBusy() then return false end
    local timeout
    local finished=false
    local function finish(...)
        if finished then return end
        finished=true
        if timeout then self.ui:unschedule(timeout) end
        if self.push_timeout==timeout then self.push_timeout=nil end
        done(...)
    end
    timeout=function() b:cancelPush("timeout");finish(false,0,0,"timeout") end
    self.push_timeout=timeout
    self.ui:scheduleIn(150,timeout)
    if not b:push(finish) then
        self.ui:unschedule(timeout)
        if self.push_timeout==timeout then self.push_timeout=nil end
        return false
    end
    return true
end
function Control:canEnergy()
    return self:ready() and self.device:hasWifiToggle()
        and not self.energy and not self:bridge():isBusy()
        and not self.network.pending_connection and not self.network.pending_connectivity_check
end
function Control:restoreHook(session)
    if session.controller and session.controller.onNetworkConnected==session.wrapper then
        session.controller.onNetworkConnected=session.raw
    end
end
function Control:finishEnergy(session,ok,success,total,reason)
    if self.energy~=session then return end
    self.energy=nil
    if session.wait then self.ui:unschedule(session.wait) end
    self:restoreHook(session)
    if ok then self.previous=session.progress end
    -- Explicit button means turn Wi-Fi off, even if it was already on.
    -- On failure, restore the original state rather than disconnecting a
    -- pre-existing connection; never report a queued position as sent.
    if session.started_radio or ok then
        self.ui:nextTick(function()
            self.network:disableWifi(nil,true)
            if self.reader.statusRefresh then self.reader:statusRefresh() end
        end)
    end
    if not self.reader.closed and not self.reader.suspended then
        self.notify(ok,success,total,reason)
    end
end
function Control:energyPush()
    if not self:canEnergy() then return false end
    local b=self:bridge()
    local session={started_radio=not self.network:isWifiOn()}
    self.energy=session
    local function finish(ok,success,total,reason)
        self:finishEnergy(session,ok,success,total,reason)
    end
    local function connected()
        if self.energy~=session then return end
        if session.wait then self.ui:unschedule(session.wait);session.wait=nil end
        if not self:ready() or not self:online() then finish(false,0,0,"network");return end
        session.progress=self:position()
        if not session.progress then finish(false,0,0,"position");return end
        if not self:push(finish) then finish(false,0,0,"busy") end
    end
    if self:online() then connected();return true end
    -- A temporary push-only connection must not automatically pull an
    -- older remote position or retry a stale queue ahead of our push.
    -- Scope the suppression to Deluxe-Sync's connect event, not KOReader.
    local controller=b.owner.progress_lifecycle_controller
    if controller and type(controller.onNetworkConnected)=="function" then
        session.controller=controller
        session.raw=rawget(controller,"onNetworkConnected")
        local original=controller.onNetworkConnected
        session.wrapper=function(c,...)
            if self.energy==session then return end
            return original(c,...)
        end
        controller.onNetworkConnected=session.wrapper
    end
    session.wait=function() finish(false,0,0,"network") end
    self.ui:scheduleIn(60,session.wait)
    local good,result=pcall(self.network.enableWifi,self.network,connected,true)
    if not good or result~=true then finish(false,0,0,"network") end
    return true
end
function Control:stop(reason)
    self:stopTimer()
    local s=self.energy
    local b=self:bridge()
    if self.push_timeout then
        self.ui:unschedule(self.push_timeout);self.push_timeout=nil
        if b then b:cancelPush(reason or "cancelled") end
    end
    if s and self.energy==s then self:finishEnergy(s,false,0,0,reason or "cancelled") end
end
return Control
