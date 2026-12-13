local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"))
package.path=root.."/readerx.koplugin/?.lua;"..package.path
local I=require("readerxidentity")
local util=require("util")
local dir=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
for _,n in ipairs{"small","large","short","unicode"} do
 local native=assert(util.partialMD5(dir.."/"..n..".fb2"))
 local actual,err=I.digest(dir.."/"..n..".fb2.zip")
 assert(actual==native,tostring(err).." "..tostring(actual).." != "..native)
end
assert(not I.digest(dir.."/multiple.fb2.zip"))
assert(not I.digest(dir.."/readme.fb2.zip"))
assert(not I.digest(dir.."/broken.fb2.zip"))
print("PASS exact KOReader partial MD5 across four single FB2 ZIPs, rejected multiple entries and corrupt archive")
local enabled=false
local server={id="a",checksum_method="binary"}
local original="legacy"
local sent
local store={getAliases=function() return {} end,getEnabledServers=function() return {server} end}
local owner={ui={document={file=dir.."/large.fb2.zip",isXPointerInDocument=function(_,xp)return xp=="valid" end},handleEvent=function(_,ev) sent=ev.args[1] end},
 store=store,getDocumentDigest=function() return original end,applyRemotePosition=function() sent="native" end}
local fail=false
local patch=assert(I.attach(owner,function() return enabled end,function()fail=true end))
assert(owner:getDocumentDigest()==original)
enabled=true;local id=owner:getDocumentDigest();assert(id==util.partialMD5(dir.."/large.fb2"))
assert(store:getAliases(id)[1].remote_document==original)
owner:applyRemotePosition({progress="valid",servers={{document=original}}})
assert(sent=="valid")
owner:applyRemotePosition({progress="invalid",servers={{document=id}}})
assert(fail and sent=="valid")
enabled=false;assert(owner:getDocumentDigest()==original)
patch:close();assert(owner:getDocumentDigest()==original and #store:getAliases(original)==0)
print("PASS opt-in, legacy alias, valid exact XPointer, invalid XPointer blocked, native checksum untouched")
