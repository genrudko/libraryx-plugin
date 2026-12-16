local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"))
package.path=root.."/readerx.koplugin/?.lua;"..package.path
local B=require("readerxbackup")
local I=require("readerxrestoreidentity")
local lfs=require("libs/libkoreader-lfs")
local base=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
local function mkdir(p) if lfs.attributes(p,"mode") then return end;local par=p:match("^(.*)/[^/]+$");if par then mkdir(par) end;assert(lfs.mkdir(p)) end
local function write(p,s) mkdir(p:match("^(.*)/[^/]+$"));local f=assert(io.open(p,"wb"));assert(f:write(s));assert(f:close()) end
local function read(p) local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
local function same(a,b)
 if type(a)~=type(b) then return false end
 if type(a)~="table" then return a==b end
 for k,v in pairs(a) do if not same(v,b[k]) then return false end end
 for k in pairs(b) do if a[k]==nil then return false end end
 return true
end
local serial={device_id="reader-id",s="quote\" backslash\\ line\n byte\000\255",n=-0.125,
 ["x y"]={true,false,"a",[-3]="z",[0]="nil string",d={e=1e-10},id="nested"}}
assert(same(serial,I.parse(I.encode(serial))))
assert(I.parse('-- comment\nreturn { a="x", [3]=false, --[=[long comment]=]\n {"x","y"} }').a=="x")
for _,bad in ipairs{
 'return (function() return {} end)()',
 'return {device_id=os.getenv("HOME")}',
 'return {x=1}; print("not allowed")',
 'return {a=1,a=2}',
 'return {a=1+2}',
 'return {["x"]=function()end}',
} do assert(not pcall(I.parse,bad),"nonliteral accepted") end
print("PASS literal settings parser roundtrip and nonliteral rejection; no evaluation of archived code")
local roots={data=base.."/data",package=base.."/package"}
local r=roots.data.."/settings.reader.lua"
local d=roots.data.."/settings/deluxe-sync/settings.lua"
local q=roots.data.."/settings/deluxe-sync/queue.lua"
local p=roots.package.."/plugins/readerx.koplugin/main.lua"
local srcR={device_id="source-native",readerx_device_name="Kindle PW5",font="source font",nested={device_id="nested value"}}
local srcD={data={device_id="source-deluxe",servers={{id="same-server",name="CrossPoint",username="test-only",capabilities={device_registration=true,device_registered=true}}},settings={auto_sync=false},other={x=2}}}
local dstR={device_id="local-native",readerx_device_name="Onyx Edison",font="old font"}
local dstD={data={device_id="local-deluxe",servers={}}}
write(r,I.encode(srcR));write(r..".old",I.encode(srcR));write(d,I.encode(srcD));write(d..".old",I.encode(srcD))
write(q,I.encode({items={{device="Kindle PW5"}}}));write(q..".old","return { items = {} }")
write(p,"return 'old suite'");write(roots.data.."/settings/profile.lua","return {font=42}")
local path=B.create(roots);local name=path:match("([^/]+)$")
write(r,I.encode(dstR));write(r..".old",I.encode({device_id="stale-native"}))
write(d,I.encode(dstD));write(d..".old",I.encode({data={device_id="stale-deluxe"}}))
write(q,"return { items = {'local pending'} }");write(q..".old","return { items = {'local old'} }")
write(p,"return 'current suite'");write(roots.data.."/settings/profile.lua","return {font=20}")
local plan=B.prepare(roots,name,true)
assert(B.inspect(B.apply(plan)))
for _,f in ipairs{r,r..".old"} do
 local v=I.read(f);assert(v.device_id=="local-native" and v.readerx_device_name=="Onyx Edison" and v.font=="source font" and v.nested.device_id=="nested value")
end
for _,f in ipairs{d,d..".old"} do
 local v=I.read(f).data;assert(v.device_id=="local-deluxe" and v.servers[1].username=="test-only" and v.servers[1].capabilities.device_registration==true and v.servers[1].capabilities.device_registered==nil and v.other.x==2)
end
assert(read(q)=="return { items = {'local pending'} }" and read(q..".old")=="return { items = {'local old'} }")
assert(read(p)=="return 'current suite'" and read(roots.data.."/settings/profile.lua")=="return {font=42}")
print("PASS portable transfer preserves local names/IDs incl .old, queue, installed plugins; imports account and settings")
-- Exact recovery remains available, including original identities and queue.
assert(B.apply(B.prepare(roots,name,false)))
assert(same(I.read(r),srcR) and same(I.read(d),srcD) and read(p)=="return 'old suite'")
assert(I.read(q).items[1].device=="Kindle PW5")
print("PASS exact recovery restores archive identity/queue/code")
-- Fresh device with no stored identity must not adopt the source identity.
for _,f in ipairs{r,r..".old",d,d..".old",q,q..".old"} do assert(os.remove(f)) end
assert(B.apply(B.prepare(roots,name,true)))
for _,f in ipairs{r,r..".old"} do local v=I.read(f);assert(v.device_id==nil and v.readerx_device_name==nil and v.font=="source font") end
for _,f in ipairs{d,d..".old"} do local v=I.read(f);assert(v.data.device_id==nil and v.data.servers[1].username=="test-only") end
assert(not lfs.attributes(q) and not lfs.attributes(q..".old"))
print("PASS new device does not import identity or source outgoing queue")
-- Native fallback (.old) and a damaged local settings file.
write(r,"invalid local settings")
write(r..".old",I.encode(dstR))
assert(B.apply(B.prepare(roots,name,true)))
assert(I.read(r).device_id=="local-native")
write(r,"invalid local settings");write(r..".old","invalid local backup")
plan=B.prepare(roots,name,true)
assert(not pcall(B.apply,plan))
assert(read(r)=="invalid local settings")
B.discard(plan)
print("PASS local identity fallback and refusal if unrecoverable")
-- Source archive can contain native executable settings; portable mode refuses
-- nonliteral inputs rather than executing them or losing local identity.
write(r,'return { device_id = "safe-native" }');write(r..".old",'return { device_id = "safe-native" }')
write(d,'return { data = {device_id = "safe-deluxe"} }')
local sentinel=roots.data.."/sentinel"
write(r,'return { device_id = (function() local f=io.open('..string.format("%q",sentinel)..',"w");f:close();return "evil" end)() }')
local evil=B.create(roots)
write(r,I.encode(dstR))
local ep=B.prepare(roots,evil:match("([^/]+)$"),true)
assert(not pcall(B.apply,ep));B.discard(ep)
assert(not lfs.attributes(sentinel) and I.read(r).device_id=="local-native")
print("PASS portable restore rejects executable settings without side effects")
