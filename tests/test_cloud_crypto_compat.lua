local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"))
package.path=root.."/readerx.koplugin/?.lua;"..package.path
local ffi=require("ffi")
local lfs=require("libs/libkoreader-lfs")
local mode=assert(os.getenv("RX27_MODE"))
local base=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
local native=ffi.loadlib
local load=ffi.load
local header_calls=0
if mode=="missing_header" then
 package.loaded["ffi/crypto_h"]=nil
 package.preload["ffi/crypto_h"]=function()header_calls=header_calls+1;error("synthetic older KOReader: no crypto_h")end
elseif mode=="native_first" then
 require("ffi/crypto")
elseif mode=="turbo_first" then
 TURBO_SSL=true;require("turbo.cdef")
elseif mode=="fallback_installed" then
 ffi.loadlib=function(name,...)
  if name=="crypto" then error("synthetic primary loader failure")end
  return native(name,...)
 end
elseif mode=="fallback_system" then
 ffi.loadlib=function(name,...)
  if name=="crypto" then error("synthetic missing KOReader crypto")end
  return native(name,...)
 end
 ffi.load=function(name,...)
  if name:find("/libs/libcrypto",1,true) or name:find("/libs/libkoreader-monolibtic",1,true) then error("synthetic bundled crypto unavailable")end
  return load(name,...)
 end
elseif mode=="no_backend" then
 ffi.loadlib=function(name,...)
  if name=="crypto" then error("synthetic crypto unavailable")end
  return native(name,...)
 end
 ffi.load=function(name,...)
  if name:find("libcrypto",1,true) or name:find("monolibtic",1,true) then error("synthetic all crypto libraries absent")end
  return load(name,...)
 end
end
local C=require("readerxcloudcrypto")
local good,detail=C.available()
if mode=="no_backend" then
 assert(not good and detail:find("synthetic",1,true))
 assert(not pcall(C.transform,base.."/none",base.."/output","synthetic archive key","settings.zip",true))
 assert(not lfs.attributes(base.."/output"))
 assert(require("readerxcloud").config("https://test.example/dav/","qa"))
 print("PASS",ffi.arch,mode,"fail closed; configuration remains loadable; no output")
 return
end
assert(good,detail)
if mode=="missing_header" then assert(header_calls==0)end
if mode=="fallback_installed" then assert(detail:match("^libcrypto%.so"))end
if mode=="fallback_system" then assert(detail=="libcrypto.so.3" or detail=="libcrypto.so.1.1" or detail=="libcrypto.so.1.0.0")end
if mode=="crypto_first" then require("ffi/crypto")end
local function read(p)local f=assert(io.open(p,"rb"));local s=f:read("*a");f:close();return s end
local input,encrypted,output=base.."/sample.zip",base.."/sample.rxcloud",base.."/restored.zip"
local f=assert(io.open(input,"wb"));assert(f:write(string.rep("ReaderX synthetic ARM compatibility test\0",2048)));assert(f:close())
local key="synthetic archive key"
local name="settings-20261217-000000-aabbcc.zip"
assert(C.transform(input,encrypted,key,name,true))
assert(C.transform(encrypted,output,key,name,false))
assert(read(input)==read(output))
assert(not pcall(C.transform,encrypted,base.."/bad","wrong synthetic key",name,false))
assert(not lfs.attributes(base.."/bad"))
assert(not pcall(C.transform,encrypted,base.."/bad",key,"other.zip",false))
assert(not lfs.attributes(base.."/bad"))
print("PASS",ffi.arch,mode,detail,"RXCB0001 roundtrip; wrong password/name rejected")
