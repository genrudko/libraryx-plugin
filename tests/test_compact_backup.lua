local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"));package.path=root.."/readerx.koplugin/?.lua;"..package.path
local B=require("readerxbackup");local lfs=require("libs/libkoreader-lfs")
local base=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
local roots={data=base.."/data",package=base.."/package"}
local function mkdir(p)if lfs.attributes(p,"mode") then return end;mkdir(p:match("^(.*)/[^/]+$"));assert(lfs.mkdir(p))end
local function write(p,s)mkdir(p:match("^(.*)/[^/]+$"));local f=assert(io.open(p,"wb"));assert(f:write(s));assert(f:close())end
local function read(p)local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
write(roots.data.."/settings.reader.lua","return { font = 'test', readerx_enabled = true }")
write(roots.data.."/settings/deluxe-sync/settings.lua","return { data = {device_id='qa'} }")
write(roots.data.."/settings/deluxe-sync/queue.lua","queue untouched")
write(roots.data.."/settings/libraryx.sqlite3","index untouched")
write(roots.package.."/plugins/readerx.koplugin/main.lua","code untouched")
local full=B.create(roots)
local compact,n=B.create(roots,true);assert(n==2)
local m=B.inspect(compact);assert(m.compact and #m.files==2)
assert(#B.list(roots)==1 and #B.listCompact(roots)==1)
write(roots.data.."/settings.reader.lua","return {font='changed'}")
local plan=B.prepare(roots,compact:match("([^/]+)$"))
local safety=B.apply(plan);assert(B.inspect(safety).compact)
assert(read(roots.data.."/settings.reader.lua"):find("readerx_enabled",1,true))
assert(read(roots.data.."/settings/deluxe-sync/queue.lua")=="queue untouched")
assert(read(roots.data.."/settings/libraryx.sqlite3")=="index untouched")
assert(read(roots.package.."/plugins/readerx.koplugin/main.lua")=="code untouched")
local latest=B.create(roots,true)
B.pruneCompact(roots,1,latest);assert(#B.list(roots)==1 and lfs.attributes(full,"mode")=="file" and lfs.attributes(latest,"mode")=="file")
print("PASS compact manifest isolation, exact restore, compact safety copy, queue/index/code retained, full backup retention")
