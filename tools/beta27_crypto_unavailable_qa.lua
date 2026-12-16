return function(r,base)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry")
 local f=assert(io.open(base.."/crypto-ui.log","w"))
 local function stop(err)f:write(err and "FAIL "..tostring(err).."\n" or "PASS TOTAL 3\n");f:close();UI:quit(err and 1 or 0)end
 UI:scheduleIn(1,function()
  local good,err=xpcall(function()
   for _=1,8 do if UI:getTopmostVisibleWidget()==r.ui then break end;UI:close(UI:getTopmostVisibleWidget())end
   local K=require("readerxcloudcrypto");local C=require("readerxcloud")
   K.available=function()return false,"synthetic unavailable crypto backend"end
   assert(r:openSettings("cloud_backups"))
   local v=r.settings_controller.view
   local function find(id)
    v:frame().anchor=nil;v:frame().page=1;v:refresh();UI:forceRePaint()
    local function scan()for _,x in ipairs(v.hits)do if x.id==id then return x end end end
    local h=scan();while not h and v:frame().page<#v.pages do v:turn(1);UI:forceRePaint();h=scan()end
    return h
   end
   local function tap(id)
    local h=assert(find(id),id);assert(h.fn,id)
    UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(h.x+h.w/2),y=math.floor(h.y+h.h/2)},time=require("ui/time").now()}));UI:forceRePaint()
   end
   tap("cloud_diagnostic")
   local w=UI:getTopmostVisibleWidget();assert(w~=v and w.text:find("synthetic unavailable crypto backend",1,true))
   UI:close(w);f:write("PASS diagnostic displays actual failure, not generic missing libcrypto\n")
   tap("cloud_config")
   local d=UI:getTopmostVisibleWidget();assert(d.input_fields and #d.input_fields==3)
   d.input_fields[1]:setText(os.getenv("RX24_DAV"));d.input_fields[2]:setText("qa");d.input_fields[3]:setText("qa-test-password")
   d.buttons[1][2].callback();UI:forceRePaint()
   assert(C.load(require("readerxbackup").roots(r.ui.libraryx)))
   assert(find("cloud_test").fn and find("cloud_browse").fn)
   f:write("PASS configure and connection/list remain accessible without crypto\n")
   for _,id in ipairs{"cloud_compact","cloud_full","cloud_local"}do
    local h=find(id);assert(not h or not h.fn,"unsafe enabled action "..id)
   end
   f:write("PASS encryption-dependent actions disabled; no plaintext upload option\n")
   local D=require("device");D.screen:shot(base.."/reports/cloud-crypto-unavailable.png")
  end,debug.traceback)
  stop(not good and err or nil)
 end)
end
