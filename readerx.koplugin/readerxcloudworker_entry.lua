-- Run only as a fresh KOReader LuaJIT program, not loaded by PluginLoader.
local script=assert(arg[0]:match("^(.*)/[^/]+$"))
package.path=script.."/?.lua;"..package.path
local work=assert(arg[1])
assert(work:match("/cloud%-%x+$"),"invalid worker path")
local json=require("json")
local Cloud=require("readerxcloud")
local raw=assert(io.stdin:read(32769))
assert(#raw<=32768,"cloud request too large")
local result=Cloud.dispatch(json.decode(raw),work)
local path=work..".result.part"
local lfs=require("libs/libkoreader-lfs")
assert(not lfs.symlinkattributes(path),"worker result already exists")
local f=assert(io.open(path,"wb"));assert(f:write(result));assert(f:close())
