local ROOT=arg[0]:match('^(.*)/tests/') or '.'
local C=dofile(ROOT..'/readerx.koplugin/readerxsynccontrol.lua')
local timers={};local ui={scheduleIn=function(_,_,f) timers[#timers+1]=f end}
local function tick()local f=table.remove(timers,1);assert(f);f()end
local off=false;local result
local c=C.new{reader={},ui=ui,network={isWifiOn=function()return not off end}}
local function session()result=nil;return {completion=function(ok)assert(result==nil);result=ok end}end
c:macroEnergyComplete(session(),true);tick();assert(result==nil);off=true;tick();assert(result==true)
off=false;c:macroEnergyComplete(session(),true);for i=1,15 do tick()end;assert(result==false)
c:macroEnergyComplete(session(),false);assert(result==false and #timers==0)
c.android={bridgeStatus=function()return {authorized=true,state_known=true,enabled=true}end}
c:macroEnergyComplete(session(),true);tick();assert(result==nil)
c.android.bridgeStatus=function()return {authorized=true,state_known=true,enabled=false}end;tick();assert(result==true)
c:macroEnergyComplete(session(),true);c.reader.suspended=true;tick();assert(result==false)
print("PASS macro waits for observed radio off; failure/timeout/suspend stop chain")
