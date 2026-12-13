-- Explicit radio sessions and optional silent periodic progress pushes.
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
    if not b.owner:canAutoSync() or b:isBusy() then return false end
    local p=self:position()
    if not p then return false end
    if not self.previous then self.previous=p;return false end
    if p==self.previous then return false end
    if b:allSent(p) then self.previous=p;return false end
    if self:online() then
        return self:push(function(ok)
            if ok then self.previous=p end
        end,nil,true)
    end
    -- Do not interfere with a radio already enabled by the reader or
    -- with a native connection attempt. Only wake an initially off radio.
    local mode=self.reader.sync_wifi_mode
    if mode~="temporary" and mode~="leave_on" then return false end
    if not self:canQuietWifi() or self.network:isWifiOn() then return false end
    return self:energyPush(mode)
end
function Control:canQuietWifi()
    -- Kindle restores saved Wi-Fi via the system's native association
    -- without running reconnectOrShowNetworkMenu (which always draws UI).
    -- Do not silently fall back to an interactive scan on other platforms.
    return self.device:hasWifiToggle()
        and self.device.isKindle and self.device:isKindle()
        and self.device.hasWifiRestore and self.device:hasWifiRestore()
        and type(self.network.restoreWifiAsync)=="function"
        and type(self.network.scheduleConnectivityCheck)=="function"
end
function Control:push(done,direction,quiet)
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
    local send=direction=="pull" and b.pull or b.push
    if not send or not send(b,finish,quiet) then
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
    if ok and session.direction~="pull" then self.previous=session.progress end
    if session.quiet and not ok and reason=="network" then
        self.connection_error_seq=self:bridge() and self:bridge().seq
    end
    if session.periodic then
        -- Only turn off a radio opened by this periodic session. On
        -- failure/cancellation restore it even in leave-on mode.
        if session.started_radio and (session.mode=="temporary" or not ok) then
            self.network:disableWifi(nil,true)
            if self.restoreWifiPreference then self.restoreWifiPreference(session.preference) end
        end
        if self.reader.statusRefresh then self.reader:statusRefresh() end
        return
    end
    -- Explicit button retains beta.8 semantics.
    if session.started_radio or ok then
        self.ui:nextTick(function()
            self.network:disableWifi(nil,true)
            if self.reader.statusRefresh then self.reader:statusRefresh() end
        end)
    end
    if not session.quiet and not self.reader.closed and not self.reader.suspended and (session.direction~="pull" or reason) then
        self.notify(ok,success,total,reason,session.direction)
    elseif self.reader.statusRefresh then self.reader:statusRefresh() end
end
function Control:energyPush(mode,direction)
    if not self:canEnergy() then return false end
    local b=self:bridge()
    direction=direction=="pull" and "pull" or "push"
    local periodic=mode=="temporary" or mode=="leave_on"
    local quiet=periodic or mode=="manual_quiet"
    if quiet and not self:canQuietWifi() then return false end
    if periodic and self.network:isWifiOn() then return false end
    local session={started_radio=not self.network:isWifiOn(),mode=mode,periodic=periodic,quiet=quiet,direction=direction}
    if periodic and self.captureWifiPreference then session.preference=self.captureWifiPreference() end
    self.connection_error_seq=nil
    self.energy=session
    if quiet and self.reader.statusRefresh then self.reader:statusRefresh() end
    local function finish(ok,success,total,reason)
        self:finishEnergy(session,ok,success,total,reason)
    end
    local function connected()
        if self.energy~=session then return end
        if session.wait then self.ui:unschedule(session.wait);session.wait=nil end
        if not self:ready() or not self:online() then finish(false,0,0,"network");return end
        if periodic and (self.reader.suspended or self.reader.closed or not b.owner:canAutoSync()
            or self.reader.sync_interval==0 or self.reader.sync_wifi_mode~=mode) then
            finish(false,0,0,"cancelled");return
        end
        session.progress=self:position()
        if periodic and session.progress and (session.progress==self.previous or b:allSent(session.progress)) then
            -- A position may change back while the radio associates.
            -- Restore the temporary radio without another request.
            session.mode="temporary"
            finish(true,0,0);return
        end
        if not session.progress then finish(false,0,0,"position");return end
        if not self:push(finish,direction,quiet) then finish(false,0,0,"busy") end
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
    if quiet then
        -- The Kindle backend's restoreWifiAsync is a direct native radio
        -- enable; scheduleConnectivityCheck with no widget emits no
        -- scanning/retry/error modal. Native network events still fire.
        local good=pcall(function()
            self.network.pending_connection=true
            if self.networkConnecting then self.networkConnecting() end
            self.network:restoreWifiAsync()
            self.network:scheduleConnectivityCheck(connected)
        end)
        if not good then finish(false,0,0,"network") end
    else
        local good,result=pcall(self.network.enableWifi,self.network,connected,true)
        if not good or result~=true then finish(false,0,0,"network") end
    end
    return true
end
function Control:status()
    if self.energy and self.energy.quiet then return "busy" end
    local b=self:bridge()
    if b and self.connection_error_seq~=nil and self.connection_error_seq==b.seq then return "error" end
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
