-- Experimental Onyx system rotation. One retry if an Activity orientation
-- lock appears to veto the vendor broadcast; no root or software rotation.
local M={}
function M.new(bridge,ui,done)
    local self={bridge=bridge,ui=ui,done=done}
    function self:finish(ok,reason)
        local p=self.pending
        if not p then return end
        self.pending=nil
        if p.poll then self.ui:unschedule(p.poll) end
        if not ok and p.unlocked then
            self.bridge.setRequestedOrientation(p.requested)
        end
        self.done(ok,reason,p.target)
    end
    function self:cancel()
        local p=self.pending
        if not p then return end
        self.pending=nil
        if p.poll then self.ui:unschedule(p.poll) end
        if p.unlocked and self.bridge.displayRotation()~=p.target then
            self.bridge.setRequestedOrientation(p.requested)
        end
    end
    function self:start()
        if self.pending then return true end
        local b=self.bridge
        local current=b.displayRotation()
        if type(current)~="number" or current%1~=0 or current<0 or current>3 then
            self.done(false,"display");return true
        end
        local p={target=(current+2)%4,requested=b.requestedOrientation(),ticks=0}
        self.pending=p
        if b.sendOnyxRotation(p.target)~=true then self:finish(false,"send");return true end
        p.poll=function()
            if self.pending~=p then return end
            if b.displayRotation()==p.target then self:finish(true);return end
            p.ticks=p.ticks+1
            if p.ticks==8 and type(p.requested)=="number" and p.requested~=-1 then
                -- AlReaderX's system mode leaves orientation to Onyx.
                -- Only release a previous Activity lock when the first
                -- broadcast has not visibly worked. Restore it on failure.
                if b.setRequestedOrientation(-1)==true then
                    p.unlocked=true
                    if b.sendOnyxRotation(p.target)~=true then self:finish(false,"send");return end
                else self:finish(false,"unlock");return end
            end
            if p.ticks>=20 then self:finish(false,"timeout");return end
            self.ui:scheduleIn(.25,p.poll)
        end
        self.ui:scheduleIn(.25,p.poll)
        return true
    end
    return self
end
return M
