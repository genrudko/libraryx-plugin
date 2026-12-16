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
    self.next_due=nil
    if self.timer then self.ui:unschedule(self.timer);self.timer=nil end
end
function Control:arm()
    self:stopTimer()
    local minutes=self.reader.sync_interval
    if not minutes or minutes<=0 or self.reader.closed or self.reader.suspended then return end
    local me=self
    self.next_due=(self.now or os.time)()+minutes*60
    self.timer=function()
        me.timer=nil;me.next_due=nil
        me:periodic()
        me:arm()
    end
    self.ui:scheduleIn(minutes*60,self.timer)
end
function Control:baseline()
    self.previous=self:position()
end
function Control:periodic()
    if self.reader.closed or self.reader.suspended or self.energy or self.android_session or not self:ready() then return false end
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
        and not self.energy and not self.android_session and not self:bridge():isBusy()
        and (self.android~=nil or (not self.network.pending_connection and not self.network.pending_connectivity_check))
end
function Control:restoreHook(session)
    if session.controller and session.controller.onNetworkConnected==session.wrapper then
        session.controller.onNetworkConnected=session.raw
    end
end
-- Optional completion callback for a user-defined macro. Never assume
-- a requested radio shutdown has happened; require observed state.
function Control:macroEnergyComplete(session,ok)
    if not session.completion then return end
    local done=session.completion;session.completion=nil
    if not ok then done(false);return end
    local tries=0
    local function poll()
        if self.reader.closed or self.reader.suspended then done(false);return end
        local off
        if self.android then
            local state=self.android.bridgeStatus and self.android.bridgeStatus()
            if state and state.authorized and state.state_known then off=state.enabled==false
            elseif self.android.wifiEnabled then off=self.android.wifiEnabled()==false end
        else
            if self.network.queryNetworkState then pcall(self.network.queryNetworkState,self.network) end
            off=self.network:isWifiOn()==false
        end
        if off then done(true);return end
        tries=tries+1
        if tries>=15 then done(false);return end
        self.ui:scheduleIn(1,poll)
    end
    self.ui:scheduleIn(.3,poll)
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
    self:macroEnergyComplete(session,ok)
end
function Control:energyPush(mode,direction,completion)
    if not self:canEnergy() then return false end
    local b=self:bridge()
    direction=direction=="pull" and "pull" or "push"
    local periodic=mode=="temporary" or mode=="leave_on"
    local quiet=periodic or mode=="manual_quiet"
    if quiet and not self:canQuietWifi() then return false end
    if periodic and self.network:isWifiOn() then return false end
    local session={started_radio=not self.network:isWifiOn(),mode=mode,periodic=periodic,quiet=quiet,direction=direction,completion=completion}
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
-- Android's stock backend opens Settings instead of toggling the radio.
-- Do not feed it into Kindle's enableWifi/disableWifi callback protocol.
function Control:restoreAndroidHooks(session)
    for _,h in ipairs(session.hooks or {}) do
        if h.controller[h.name]==h.wrapper then h.controller[h.name]=h.raw end
    end
end
function Control:finishAndroid(session,ok,success,total,reason)
    if self.android_session~=session then return end
    self.android_session=nil
    if session.poll then self.ui:unschedule(session.poll) end
    self:restoreAndroidHooks(session)
    if ok and session.direction=="push" then self.previous=session.progress end
    local closing=self.reader.closed or reason=="closed" or reason=="suspend" or reason=="cancelled"
    local direct_off=false
    -- Do not disable an already connected radio after a failed transfer.
    if ok or session.direct_on then direct_off=self.android.setWifi(false)==true end
    if session.quiet and not ok and reason=="network" then
        self.connection_error_seq=self:bridge() and self:bridge().seq
    end
    if not closing then
        if ok and not direct_off then
            -- A pull can produce a native conflict dialog on the next tick.
            -- Leave it visible; user can switch Wi-Fi off in the system panel.
            self.notify(true,success,total,"manual_off",session.direction)
        elseif not ok and not session.quiet then
            self.notify(false,success,total,reason,session.direction)
        elseif session.direction=="push" and not session.quiet then
            self.notify(true,success,total,nil,session.direction)
        end
    end
    if self.reader.statusRefresh then self.reader:statusRefresh() end
    if direct_off and self.reader.watchAndroidWifi and not closing then
        self.reader:watchAndroidWifi()
    elseif direct_off then
        self.ui:scheduleIn(2,function()
            if not self.reader.closed then
                if self.network.queryNetworkState then pcall(self.network.queryNetworkState,self.network) end
                if self.reader.statusRefresh then self.reader:statusRefresh() end
            end
        end)
    end
    self:macroEnergyComplete(session,ok and direct_off and not closing)
end
function Control:pollAndroid(session)
    if self.android_session~=session then return end
    if session.poll then self.ui:unschedule(session.poll);session.poll=nil end
    if self.reader.closed then self:finishAndroid(session,false,0,0,"closed");return end
    if self.reader.suspended then return end
    if self.reader.statusRefresh then self.reader:statusRefresh() end
    if (self.now or os.time)()>=session.deadline then
        self:finishAndroid(session,false,0,0,"network");return
    end
    if self.android.wifiConnected() and self.network:isOnline() then
        if not self:ready() or self:bridge():isBusy() then
            self:finishAndroid(session,false,0,0,"busy");return
        end
        session.phase="transfer";session.progress=self:position()
        if not session.progress then self:finishAndroid(session,false,0,0,"position");return end
        local done=function(...) self:finishAndroid(session,...) end
        if not self:push(done,session.direction,session.quiet) then self:finishAndroid(session,false,0,0,"busy") end
        return
    end
    session.poll=function() self:pollAndroid(session) end
    self.ui:scheduleIn(1,session.poll)
end
function Control:androidEnergy(direction,completion)
    if not self.android or not self:canEnergy() then return false end
    local b=self:bridge()
    local capability=self.android.bridgeStatus and self.android.bridgeStatus()
    local session={direction=direction=="pull" and "pull" or "push",phase="connect",
        deadline=(self.now or os.time)()+90,hooks={},completion=completion,
        quiet=self.reader.energy_sync_mode=="quiet" and capability and capability.authorized==true}
    self.connection_error_seq=nil
    self.android_session=session
    -- While the explicitly requested exchange is pending, do not allow
    -- native auto-pull on Android focus/resume to race the manual operation.
    local c=b.owner.progress_lifecycle_controller
    if c then for _,name in ipairs{"onNetworkConnected","onResume","onSuspend"} do
        local old=c[name]
        if type(old)=="function" then
            local h={controller=c,name=name,raw=rawget(c,name)}
            h.wrapper=function(owner,...)
                if self.android_session==session then return end
                return old(owner,...)
            end
            c[name]=h.wrapper;session.hooks[#session.hooks+1]=h
        end
    end end
    if self.reader.statusRefresh then self.reader:statusRefresh() end
    if not self.android.wifiConnected() then
        local enabled=self.android.wifiEnabled and self.android.wifiEnabled()
        if enabled~=true then session.direct_on=self.android.setWifi(true)==true end
        if not session.direct_on then
            session.quiet=false
            if not self.android.openWifi() then
                self:finishAndroid(session,false,0,0,"network");return true
            end
        end
    end
    self:pollAndroid(session)
    return true
end
function Control:resumeAndroid()
    local s=self.android_session
    if s and s.phase=="connect" then self:pollAndroid(s) end
end
function Control:cancelAndroid()
    local s=self.android_session
    if not s then return false end
    if s.phase=="transfer" then
        local b=self:bridge()
        if self.push_timeout then self.ui:unschedule(self.push_timeout);self.push_timeout=nil end
        if b then b:cancelPush("cancelled") end
    end
    self:finishAndroid(s,false,0,0,"cancelled")
    return true
end
function Control:status()
    if self.android_session then return "busy" end
    if self.energy and self.energy.quiet then return "busy" end
    local b=self:bridge()
    if b and self.connection_error_seq~=nil and self.connection_error_seq==b.seq then return "error" end
end
function Control:stop(reason)
    self:stopTimer()
    local s=self.energy
    local a=self.android_session
    local b=self:bridge()
    if self.push_timeout then
        self.ui:unschedule(self.push_timeout);self.push_timeout=nil
        if b then b:cancelPush(reason or "cancelled") end
    end
    if s and self.energy==s then self:finishEnergy(s,false,0,0,reason or "cancelled") end
    if a and self.android_session==a then self:finishAndroid(a,false,0,0,reason or "cancelled") end
end
return Control
