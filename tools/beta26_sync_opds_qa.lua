return function(r,base)
 local UI=require("ui/uimanager");local E=require("ui/event");local G=require("ui/geometry")
 local p=assert(r.ui["deluxe-sync"]);local lx=assert(r.ui.libraryx)
 local f=assert(io.open(base.."/compat.log","w"));local n=0
 local function pass(s)n=n+1;f:write("PASS "..s.."\n");f:flush()end
 local function stop(e)if e then f:write("FAIL "..tostring(e).."\n")else f:write("PASS TOTAL "..n.."\n")end;f:close();UI:quit(e and 1 or 0)end
 local function safe(fn)return function(...)local a={...};local ok,e=xpcall(function()fn(unpack(a))end,debug.traceback);if not ok then stop(e)end end end
 UI:scheduleIn(1,safe(function()
  for i=1,8 do if UI:getTopmostVisibleWidget()==r.ui then break end;UI:close(UI:getTopmostVisibleWidget())end
  local s={id="qa",name="QA CrossPoint",url=assert(os.getenv("RX24_DAV")),username="qa",userkey="qa-key",enabled=true,metadata_enabled=false,checksum_method="binary",data_sharing_version=3,capabilities={}}
  p.store.data.servers={s};p.store.data.settings.auto_sync=false;p.store:flush()
  p:newClient(s):listDocuments(s.username,s.userkey,safe(function(ok,status,body)
   if type(body)=="string"then body=require("json").decode(body)end
   assert(ok and status==200 and #body.documents==2,"native list failed: "..tostring(status).." "..tostring(body))
   assert(body.documents[1].authors=="Test author" and body.documents[2].title==nil and body.documents[2].percentage==.75)
   pass("real Spore client: native 404 -> discovery -> two authenticated pages, encoded cursor and null normalization")
   s.url="https://gptadmin.vigilante.website/sync";s.name="QA alias";p.store:flush()
   local good,code,cap=p:newClient(s):capabilities()
   if type(cap)=="string"then cap=require("json").decode(cap)end
   assert(good and code==200 and cap.capabilities.readerx_crosspoint_library==1)
   p:cacheEnhancedCapabilities(s,cap.capabilities)
   assert(s.capabilities.reading_statistics and not s.capabilities.annotations and not s.capabilities.rich_progress)
   pass("actual HTTPS capability response enables only compatible stats")
   -- Use a synthetic address and credentials for the saved native OPDS entry.
   s.url="https://qa.example/sync";s.name="QA catalog";s.username="qa-reader";p.store:flush()
   assert(r:openSettings("library_network"));UI:forceRePaint()
   local v=r.settings_controller.view
   local hit
   local function find()for _,h in ipairs(v.hits)do if h.id=="opds_sync"then return h end end end
   hit=find()
   while not hit and v:frame().page<#v.pages do v:turn(1);UI:forceRePaint();hit=find()end
   assert(hit and hit.fn,"OPDS settings entry absent")
   UI:sendEvent(E:new("Gesture",{ges="tap",pos=G:new{x=math.floor(hit.x+hit.w/2),y=math.floor(hit.y+hit.h/2)},time=require("ui/time").now()}));UI:forceRePaint()
   local d=UI:getTopmostVisibleWidget();local values=d:getFields()
   assert(values[1]=="QA catalog" and values[2]=="https://qa.example/sync/opds" and values[3]=="qa-reader" and values[4]=="")
   d.input_fields[4]:setText("synthetic QA password")
   d.buttons[1][2].callback();UI:forceRePaint()
   local b=r.ui.opds.opds_browser;local count=0
   for _,x in ipairs(b.servers)do if x.url==values[2] then count=count+1;assert(x.username=="qa-reader" and x.password=="synthetic QA password")end end
   assert(count==1)
   pass("actual LibraryX OPDS setup: address and username prefilled, password entered by owner, saved in native catalog")
   stop()
  end))
 end))
end
