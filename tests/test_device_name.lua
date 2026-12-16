local D=dofile("readerx.koplugin/readerxdevice.lua")
local data={device_id="unchanged"}
local s={readSetting=function(_,k)return data[k] end,saveSetting=function(_,k,v)data[k]=v end,
    delSetting=function(_,k)data[k]=nil end,flush=function()end}
assert(D.get(s,"KindlePaperWhite5")=="KindlePaperWhite5")
assert(D.set(s,"  Onyx Edison  ") and D.get(s,"other")=="Onyx Edison")
assert(D.set(s,"Киндл Геннадия") and D.get(s,"other")=="Киндл Геннадия")
assert(D.set(s,string.rep("я",48)))
for _,x in ipairs{string.rep("x",49),string.rep("я",49),"line\nbreak","\t",string.char(255),string.char(192,128),string.char(237,160,128),string.char(244,144,128,128)} do
    assert(not D.set(s,x),"invalid name accepted")
end
assert(D.get(s,"other")==string.rep("я",48))
assert(D.set(s,"   ") and D.get(s,"Kindle")=="Kindle")
assert(data.device_id=="unchanged" and data.readerx_device_name==nil)
print("PASS local UTF-8 device names, model fallback, trim/reset, bounds/control validation, ID unchanged")
local id=D.newId();assert(#id==32 and id:match("^%x+$") and D.newId()~=id)
local caps={device_registered=true,device_registration=true}
local store={data={device_id="old",servers={{capabilities=caps}}},flush=function()end}
assert(not D.replaceDeluxeId(store,function()return false end))
assert(store.data.device_id=="old" and caps.device_registered)
local ok,new=D.replaceDeluxeId(store,function(i)return store.data.device_id==i end)
assert(ok and new~=id and #new==32 and caps.device_registered==nil and caps.device_registration)
assert(data.device_id=="unchanged")
print("PASS explicit random Deluxe ID repair, verification failure rollback, native ID not changed")
