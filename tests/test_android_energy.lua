local C=dofile("readerx.koplugin/readerxsynccontrol.lua")
local timer,now,wifi,connected,allowed,open,off,on,sends,notices={},0,false,false,true,0,0,0,{},{}
local reader={energy_sync_mode="quiet",sync_interval=0}
local U={scheduleIn=function(_,_,fn)timer[fn]=true end,unschedule=function(_,fn)timer[fn]=nil end}
local D={hasWifiToggle=function()return true end}
local net={isOnline=function()return connected end,pending_connection=true}
local A={
 wifiConnected=function()return connected end,wifiEnabled=function()return wifi end,
 bridgeStatus=function()return {authorized=allowed} end,
 setWifi=function(v) if not allowed then return false end;wifi=v;if not v then connected=false;off=off+1 else on=on+1 end;return true end,
 openWifi=function()open=open+1;return true end
}
local lifecycle={onResume=function()error("unexpected native resume")end,onSuspend=function()error("unexpected native suspend")end,onNetworkConnected=function()error("unexpected native connect")end}
local owner={ui={document={}},canManualSync=function()return true end,getCurrentProgress=function()return "pos"end,progress_lifecycle_controller=lifecycle}
local b={owner=owner,seq=1,isBusy=function()return false end,allSent=function()return false end,
 push=function(_,done,quiet)sends[#sends+1]={done,quiet,"push"};return true end,
 pull=function(_,done,quiet)sends[#sends+1]={done,quiet,"pull"};return true end,cancelPush=function()end}
reader.sync_bridge=b
local c=C.new{reader=reader,device=D,network=net,ui=U,android=A,now=function()return now end,notify=function(...)notices[#notices+1]={...}end}
assert(c:canEnergy()==true and c:androidEnergy("push"))
assert(on==1 and open==0 and #sends==0 and c:status()=="busy")
lifecycle:onResume();lifecycle:onNetworkConnected()
connected=true;c:resumeAndroid()
assert(#sends==1 and sends[1][2]==true)
sends[1][1](true,1,1)
assert(off==1 and #notices==0 and not c.android_session)
assert(c:androidEnergy("pull"));connected=true;c:resumeAndroid()
assert(sends[2][3]=="pull");sends[2][1](true,1,1)
assert(off==2 and #notices==0)
allowed=false
assert(c:androidEnergy("push") and open==1)
reader.suspended=true;c:pollAndroid(c.android_session);assert(#sends==2)
reader.suspended=false;wifi=true;connected=true;c:resumeAndroid()
assert(#sends==3 and sends[3][2]==false)
sends[3][1](true,1,1)
assert(notices[1][4]=="manual_off" and wifi)
connected=false;wifi=false;assert(c:androidEnergy("pull"))
now=100;c:resumeAndroid()
assert(not c.android_session and notices[2][4]=="network" and #sends==3)
assert(c:androidEnergy("push"));assert(c:cancelAndroid() and not c.android_session)
assert(c:canEnergy()==true)
print("PASS Android helper quiet push/pull, manual settings fallback, resume, timeout, cancellation")
