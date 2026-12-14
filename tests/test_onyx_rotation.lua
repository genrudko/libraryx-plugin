local M=dofile("readerx.koplugin/readerxrotation.lua")
local scheduled,events,done={}, {}, {}
local current,requested=0,1
local b={displayRotation=function()return current end,requestedOrientation=function()return requested end,
 sendOnyxRotation=function(x)events[#events+1]={"send",x};return true end,
 setRequestedOrientation=function(x)events[#events+1]={"lock",x};requested=x;return true end}
local ui={scheduleIn=function(_,_,f)scheduled[f]=true end,unschedule=function(_,f)scheduled[f]=nil end}
local c=M.new(b,ui,function(...)done[#done+1]={...}end)
local function ticks(n)for _=1,n do local f=next(scheduled);if not f then return end;scheduled[f]=nil;f()end end
assert(c:start() and c:start() and #events==1 and events[1][2]==2)
current=2;ticks(1);assert(done[1][1] and not c.pending and requested==1)
assert(c:start() and events[2][2]==0)
ticks(8);assert(events[3][1]=="lock" and events[3][2]==-1 and events[4][2]==0)
current=0;ticks(1);assert(done[2][1] and requested==-1)
requested=9;assert(c:start());ticks(20)
assert(not done[3][1] and done[3][2]=="timeout" and requested==9 and not c.pending)
assert(c:start());ticks(8);c:cancel()
assert(requested==9 and not next(scheduled) and #done==3)
current=3;assert(c:start());assert(events[#events][2]==1);c:cancel()
current=nil;assert(c:start() and done[4][2]=="display")
print("PASS Onyx target 0/180 and 270/90, one retry, confirmed success, timeout and restore, cancellation")
