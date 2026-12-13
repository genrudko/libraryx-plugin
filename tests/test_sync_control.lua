local ROOT=arg[0]:match('^(.*)/tests/') or '.'
local M=dofile(ROOT..'/readerx.koplugin/readerxsync.lua')
local Control=dofile(ROOT..'/readerx.koplugin/readerxsynccontrol.lua')
local n=0
local function check(v,msg) assert(v,msg);n=n+1 end
local s1={id="a"};local s2={id="b"}
local enabled={s1,s2}
local calls,notices,timers,order={},{},{},{}
local progress,auto="x1",true
local reader={sync_interval=5}
local owner={PLUGIN_VERSION="0.2.0.7",store={},queue={},ui={document={}},progress_lifecycle_controller={}}
function owner.store:getEnabledServers() return enabled end
function owner.store:getAliases() return {} end
function owner.queue:list() return {} end
function owner:getDocumentDigest() return "book" end
function owner:getServerDocumentDigest(s) return "book"..s.id end
function owner:getCurrentProgress() return progress end
function owner:canManualSync() return #enabled>0 and not self.preview end
function owner:canAutoSync() return auto end
function owner.progress_lifecycle_controller:onNetworkConnected() order[#order+1]="native_connect" end
function owner:newClient(s)
 local c={}
 function c:updateProgress(u,k,p,cb)
  calls[#calls+1]={s=s,p=p,cb=cb}
  order[#order+1]="send_"..s.id
 end
 function c:getProgress() end
 return c
end
function owner:pushAll()
 for _,s in ipairs(enabled) do
  local p={document="book"..s.id,progress=progress,metadata={title="test"}}
  local function send(value)
   self:newClient(s):updateProgress("u","k",value,function(ok,status)
    if status==400 and value.metadata then send{document=value.document,progress=value.progress} end
   end)
  end
  send(p)
 end
end
local b=assert(M.attach(owner,function() end,{decode=function() return {} end}))
reader.sync_bridge=b
local U={}
function U:scheduleIn(t,fn) timers[fn]=t end
function U:unschedule(fn) timers[fn]=nil end
function U:nextTick(fn) fn() end
local wifi,online=false,false
local radio_calls=0
local net={}
function net:isWifiOn() return wifi end
function net:isOnline() return online end
function net:enableWifi(cb)
 radio_calls=radio_calls+1;order[#order+1]="wifi_on";wifi=true;self.connected=cb;return true
end
function net:disableWifi() radio_calls=radio_calls+1;order[#order+1]="wifi_off";wifi=false;online=false end
local dev={hasWifiToggle=function() return true end}
local c=Control.new{reader=reader,device=dev,network=net,ui=U,notify=function(...) notices[#notices+1]={...} end}
c:baseline();c:arm();check(timers[c.timer]==300,"interval")
progress="x2"
check(not c:periodic() and #calls==0 and radio_calls==0,"offline does not wake radio")
wifi,online=true,true;auto=false
check(not c:periodic() and #calls==0,"native auto disabled")
auto=true
check(c:periodic() and #calls==2,"periodic push changed")
check(not c:periodic(),"no overlapping send")
calls[1].cb(true,200,{})
check(c.previous=="x1","wait for all")
calls[2].cb(true,200,{})
check(c.previous=="x2" and not c:periodic(),"unchanged skipped after all ack")
progress="x3";owner.preview=true
check(not c:periodic(),"preview excluded");owner.preview=nil
reader.suspended=true;check(not c:periodic(),"suspend excluded");reader.suspended=false
wifi,online=false,false
check(c:energyPush() and wifi and #calls==2,"radio starts before push")
check(not c:energyPush(),"duplicate session")
owner.progress_lifecycle_controller:onNetworkConnected()
check(order[#order]=="wifi_on","native connect pull suppressed")
online=true;net.connected()
check(#calls==4 and wifi,"push after connectivity")
calls[3].cb(false,400,{})
check(#calls==5 and wifi,"fallback is still in same session")
calls[4].cb(true,200,{})
check(wifi and #notices==0,"wait fallback")
calls[5].cb(true,202,{})
check(not wifi and notices[1][1] and notices[1][2]==2 and notices[1][3]==2,"turn off only after both responses")
owner.progress_lifecycle_controller:onNetworkConnected()
check(order[#order]=="native_connect","native connect restored")
wifi,online=true,true
check(c:energyPush() and #calls==7,"already online")
calls[6].cb(true,401,{})
calls[7].cb(false,500,{})
check(wifi and not notices[2][1],"existing connection preserved on failure")
wifi,online=false,false
check(c:energyPush(),"connection timeout test")
local wait=c.energy.wait;wait()
check(not wifi and notices[3][4]=="network" and #calls==7,"no false success on connect timeout")
net.connected();check(#calls==7,"late connection ignored")
wifi,online=true,true
check(c:energyPush(),"push timeout")
local timeout=c.push_timeout;timeout()
check(notices[4][4]=="timeout" and not notices[4][1],"push timeout reported")
calls[8].cb(true,200,{});calls[9].cb(true,200,{})
check(#notices==4,"late responses no second result")
c:stop("closed");check(not c.timer and not c.push_timeout,"lifecycle cleanup")
b:close()
print("ReaderX beta8 periodic and energy control PASS checks="..n)
