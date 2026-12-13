local ROOT=arg[0]:match('^(.*)/tests/') or '.'
local M=dofile(ROOT..'/readerx.koplugin/readerxsync.lua')
local s1={id="a"};local s2={id="b"}
local enabled={s1};local items={};local progress="x1";local now=100;local notices=0
local calls={}
local host={PLUGIN_VERSION="0.2.0.7",store={},queue={}}
function host.store:getEnabledServers() return enabled end
function host.store:getAliases() return {{server_id="a",remote_document="alias"}} end
function host.queue:list() return items end
function host:getDocumentDigest() return "book" end
function host:getServerDocumentDigest(s) return "book"..s.id end
function host:getCurrentProgress() return progress end
function host:canManualSync() return true end
function host:onDeluxeSyncPushProgress() end
function host:onDeluxeSyncPullProgress() end
function host:onDeluxeSyncToggleAutoSync() end
function host:newClient(server)
 local c={}
 function c:updateProgress(u,k,p,cb) calls[#calls+1]={cb=cb,doc=p.document,p=p.progress};return "unchanged" end
 function c:getProgress(u,k,d,cb) calls[#calls+1]={cb=cb,doc=d};return "unchanged" end
 return c
end
local original=host.newClient
local b=assert(M.attach(host,function() notices=notices+1 end,{now=function() return now end,decode=function(s) return s=="{}" and {} or {progress="r"} end}))
assert(M.find({["deluxe-sync"]=host})==host)
assert(M.available({["deluxe-sync"]=host},"deluxe_push"))
host.onDeluxeSyncPushProgress=setmetatable({},{__call=function() end})
assert(M.available({["deluxe-sync"]=host},"deluxe_push"))
assert(b:state()=="idle")
local callback_count=0
local function cb(ok,status,body) callback_count=callback_count+1;return body end
local function push(s,p) return host:newClient(s):updateProgress("user","key",{document="book"..s.id,progress=p},cb) end
local function pull(s,doc) return host:newClient(s):getProgress("user","key",doc or "book"..s.id,cb) end
assert(push(s1,"x1")=="unchanged" and b:state()=="busy")
assert(calls[1].cb(true,200,"response")=="response" and callback_count==1 and b:state()=="sent")
progress="x2";assert(b:state()=="dirty")
pull(s1,"alias");assert(b:state()=="busy");calls[2].cb(true,200,{progress="remote"});assert(b:state()=="received")
pull(s1);calls[3].cb(true,200,"{}");assert(b:state()=="empty")
push(s1,progress);calls[4].cb(false,nil,"offline");items={{server_id="a",document="booka"}};assert(b:state()=="queued")
items[1].retry_blocked=true;assert(b:state()=="error")
items={};assert(b:state()=="error")
push(s1,progress);push(s1,progress);calls[6].cb(true,202,{});assert(b:state()=="busy");calls[5].cb(false,401,{});assert(b:state()=="sent")
enabled={s1,s2};assert(b:state()=="partial")
push(s2,progress);calls[7].cb(true,200,{});assert(b:state()=="sent")
pull(s2,"another-book");assert(b:state()=="sent");calls[8].cb(true,200,{progress="other"});assert(b:state()=="sent")
push(s1,progress);now=300;assert(b:state()=="error");calls[9].cb(true,200,{});assert(b:state()=="error")
b:close();assert(host.newClient==original and b:state()=="idle" and notices>0)
assert(not M.attach({PLUGIN_VERSION="different",newClient=original},function() end))
assert(not M.available({},"deluxe_push"))
print("ReaderX sync observer: callbacks, current-book isolation, aliases, queue, multi-server, timeout, restore PASS")
