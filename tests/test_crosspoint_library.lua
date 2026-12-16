local p=assert(os.getenv("RX26_DELUXE"))
package.path=p.."/?.lua;"..package.path
package.loaded["ui/uimanager"]={}
package.loaded.logger={}
package.loaded.socketutil={}
package.loaded.DiagnosticLog={log=function()end}
package.loaded.UrlUtil={}
local C=dofile(p.."/SyncClient.lua")
local json=require("json")
local function run(mode)
 local c=setmetatable({},{__index=C})
 local calls=0
 function c:capabilitiesAsync(cb)cb(true,200,{capabilities={readerx_crosspoint_library=mode=="unsupported" and nil or 1}})end
 if mode=="unsupported" then function c:capabilitiesAsync(cb)cb(false,404,{})end end
 function c:_async(method,user,key,params,cb)
  if method=="list_documents" then
   if mode=="native" then return cb(true,200,{documents={{document="native"}}})end
   return cb(false,404,{})
  end
  assert(method=="readerx_crosspoint_library" and user=="qa" and key=="key" and params.limit==500 and params.include_history==1)
  calls=calls+1
  if mode=="error" then return cb(false,503,{})end
  if calls==1 then assert(params.cursor==nil);return cb(true,200,{items={{document=string.rep("a",32),title="A",author="Author",percentage=.5}},next="next-token"})end
  assert(params.cursor=="next-token")
  if mode=="cycle" then return cb(true,200,{items={},next="next-token"})end
  cb(true,200,json.decode('{"items":[{"document":"'..string.rep("b",32)..'","title":null,"author":"B"},{"document":"'..string.rep("a",32)..'"}],"next":null}'))
 end
 local result
 c:listDocuments("qa","key",function(ok,code,data)assert(not result);result={ok,code,data}end)
 assert(result)
 if mode=="valid" then assert(result[1] and #result[3].documents==2 and result[3].documents[1].authors=="Author" and result[3].documents[2].title==nil and result[3].documents[2].authors=="B" and calls==2)
 elseif mode=="native" then assert(result[1] and result[3].documents[1].document=="native" and calls==0)
 elseif mode=="unsupported" then assert(not result[1] and result[2]==404 and calls==0)
 else assert(not result[1])end
end
for _,m in ipairs{"valid","native","unsupported","cycle","error"} do run(m)end
print("PASS packaged CrossPoint library: two pages, JSON nulls, author mapping, deduplication, native fallback unchanged, unsupported and interrupted catalog")
