-- Portable reading modes, explicitly separated from local hardware/network.
local Bars=require("readerxbars")
local M={KEY="readerx_modes_v1",MAX=24}
local function clone(x)
 if type(x)~="table" then return x end
 local y={};for k,v in pairs(x) do y[k]=clone(v) end;return y
end
local function int(x,lo,hi) return type(x)=="number" and x==math.floor(x) and x>=lo and x<=hi and x or nil end
local function bool(x) if type(x)=="boolean" then return x end end
function M.normalize(p,r,portable)
 if type(p)~="table" or p.version~=1 then return nil end
 local q={version=1}
 if type(p.layout)=="table" then
  local a=p.layout
  q.layout={scale=int(a.scale,80,130),enabled=bool(a.enabled),wifi=bool(a.wifi),sync=bool(a.sync),ticks=bool(a.ticks)}
  if a.bars==false then q.layout.bars=false elseif type(a.bars)=="table" then q.layout.bars=Bars.normalize(a.bars) end
  if type(a.spacing)=="table" then
   q.layout.spacing={};for _,k in ipairs{"top_edge","bottom_edge","top_gap","bottom_gap"} do q.layout.spacing[k]=int(a.spacing[k],0,48) or false end
  end
  if type(a.footer)=="table" then
   local F=require("readerxfooteractions");q.layout.footer={}
   for k,v in pairs(F.defaults) do if F.valid(k,a.footer[k]) then q.layout.footer[k]=a.footer[k] end end
  end
 end
 if type(p.typography)=="table" then
  local a=p.typography;q.typography={}
  for k,bounds in pairs{font_size={12,255},line_spacing={50,200},margin_1={0,128},margin_2={0,128},margin_3={0,128},margin_4={0,128}} do q.typography[k]=int(a[k],bounds[1],bounds[2]) end
  if r and r.styles and r.styles.styles and r.styles.styles.validate(a.style) then q.typography.style=r.styles.styles.copy(a.style) end
 end
 if type(p.controls)=="table" and r and r.zones then
  local z=r.zones;local a=p.controls
  q.controls={enabled=bool(a.enabled)}
  if type(a.sizes)=="table" then q.controls.sizes=z.zones.normalizeSizes(a.sizes) end
  if type(a.quick)=="table" then q.controls.quick=z.quick_model.normalize(a.quick) end
  if type(a.short)=="table" then
   q.controls.short={}
   for i=1,9 do local v=a.short[i];if type(v)=="number" and z.zones.COMMAND[v] then q.controls.short[i]=v end end
  end
  if not portable then q.controls.hold=int(a.hold,0,9) end
 end
 if not portable then
  if type(p.energy)=="table" then q.energy={interval=int(p.energy.interval,0,120),wifi=({online=true,temporary=true,leave_on=true})[p.energy.wifi] and p.energy.wifi or nil,mode=({normal=true,quiet=true})[p.energy.mode] and p.energy.mode or nil} end
  if type(p.display)=="table" then q.display={night=bool(p.display.night),light=int(p.display.light,0,100),warmth=int(p.display.warmth,0,100)} end
 end
 return q
end
function M.capture(r,groups)
 local p={version=1}
 if groups.layout then
  p.layout={enabled=r.enabled,scale=r.scale,spacing=clone(r.spacing),wifi=r.show_wifi,sync=r.show_sync,ticks=r.subchapter_ticks,bars=r.bars and Bars.normalize(r.bars) or false,footer=clone(r.footer_actions)}
 end
 if groups.typography then
  p.typography={}
  for _,f in ipairs(require("readerxtypography").fields(r)) do p.typography[f.key]=f.value end
  if r.styles and r.styles.format and not r.styles.preview_active then p.typography.style=clone(r.styles.draft) end
 end
 if groups.controls and r.zones then
  local z=r.zones;p.controls={enabled=z.enabled,sizes=clone(z.sizes),quick=clone(z.quick_menu),short=clone(z.profile.short),hold=z.hold_zone}
 end
 if groups.energy then p.energy={interval=r.sync_interval,wifi=r.sync_wifi_mode,mode=r.energy_sync_mode} end
 if groups.display then
  local D=require("device");local d=D:getPowerDevice()
  p.display={night=G_reader_settings:isTrue("night_mode")}
  if D:hasFrontlight() and d.fl_max and d.fl_max>0 then p.display.light=math.floor(d:frontlightIntensity()/d.fl_max*100+.5) end
  if D:hasNaturalLight() and d.fl_warmth_max and d.fl_warmth_max>0 then p.display.warmth=math.floor(d:frontlightWarmth()/d.fl_warmth_max*100+.5) end
 end
 return M.normalize(p,r,false)
end
function M.preset(id,r)
 local p={version=1}
 if id=="normal" then p.layout={enabled=true,bars=false,scale=100};p.display={night=false}
 elseif id=="night" then
  local b=Bars.default();b.header=false
  p.layout={enabled=true,bars=b,scale=100};p.typography={font_size=28};p.display={night=true,light=12,warmth=80}
 elseif id=="onehand" then
  p.controls={enabled=true,sizes={left=25,right=25,top=20,bottom=35},short={2,2,2,2,16,1,1,1,1}}
 elseif id=="energy" then p.energy={interval=0,wifi="online",mode="quiet"}
 elseif id=="immersive" then
  local b=Bars.default();b.header=false;b.ruler=false;b.status=false
  p.layout={enabled=true,bars=b}
 else return nil end
 return M.normalize(p,r,false)
end
function M.load(r,portable)
 local raw=G_reader_settings:readSetting(M.KEY,{})
 local out={}
 for i,v in ipairs(type(raw)=="table" and raw or {}) do
  if #out>=M.MAX then break end
  if type(v)=="table" then
   local name=require("readerxdevice").normalize(v.name)
   local p=M.normalize(v.profile,r,portable)
   if name and p then out[#out+1]={name=name,profile=p} end
  end
 end
 return out
end
function M.save(r,name,p)
 name=require("readerxdevice").normalize(name)
 p=M.normalize(p,r,false)
 if not name or not p then return false,"invalid" end
 local all=M.load(r)
 for _,x in ipairs(all) do if x.name==name then return false,"duplicate" end end
 if #all>=M.MAX then return false,"limit" end
 all[#all+1]={name=name,profile=p};G_reader_settings:saveSetting(M.KEY,all);G_reader_settings:flush();return true
end
function M.remove(r,index)
 local all=M.load(r);if not all[index] then return false end
 table.remove(all,index);G_reader_settings:saveSetting(M.KEY,all);G_reader_settings:flush();return true
end
local function save(k,v)
 if v==nil then G_reader_settings:delSetting("readerx_"..k) else G_reader_settings:saveSetting("readerx_"..k,v) end
end
function M.apply(r,p,restoring)
 p=M.normalize(p,r,false)
 if not p or r.closed or (r.styles and r.styles.preview_active) or (r.sync_bridge and r.sync_bridge:isBusy()) then return false,"busy" end
 local previous=M.capture(r,{layout=p.layout~=nil,typography=p.typography~=nil,controls=p.controls~=nil,energy=p.energy~=nil,display=p.display~=nil})
 if not restoring then
  G_reader_settings:saveSetting("readerx_mode_previous_v1",previous)
  G_reader_settings:saveSetting("readerx_mode_previous_book_v1",previous.typography and r.ui.document and require("ffi/sha2").sha256(r.ui.document.file or "") or nil)
  G_reader_settings:flush()
 end
 if p.typography then
  local a=p.typography
  if a.style and r.styles and r.styles.format then
   if not r.styles:_update(a.style) or not r.styles:_commit("book") then return false,"style" end
  end
  for _,f in ipairs(require("readerxtypography").fields(r)) do if a[f.key]~=nil then f.apply(a[f.key]) end end
 end
 if p.layout then
  local a=p.layout
  for k,field in pairs{enabled="enabled",scale="scale",wifi="show_wifi",sync="show_sync",ticks="subchapter_ticks"} do
   if a[k]~=nil then r[field]=a[k];save(field,a[k]) end
  end
  if a.spacing then for k,v in pairs(a.spacing) do r.spacing[k]=v or nil;save(k,v or nil) end end
  if a.footer then for k,v in pairs(a.footer) do r:setFooterAction(k,v) end end
  if a.bars~=nil then r:setBars(a.bars or nil) end
  r:freeText();r.chapter_marker_cache=nil;r:sync();if r.active then r:reflow();r:refresh(true) end
 end
 if p.controls and r.zones then
  local a=p.controls;local z=r.zones
  if a.enabled~=nil then z.enabled=a.enabled end
  if a.short then for i,v in pairs(a.short) do z.profile.short[i]=v end end
  if a.sizes then z:_setSizes(a.sizes) end
  if a.quick then z:_setQuickMenu(a.quick) end
  if a.hold~=nil then z.hold_zone=a.hold;G_reader_settings:saveSetting("crossreader_energy_sync_hold_zone",a.hold);z:_registerEnergyHold() end
  z:_save();z:ensurePriority()
 end
 if p.energy then
  local a=p.energy
  if a.mode then r:setEnergySyncMode(a.mode) end
  if a.wifi and not r.android_bridge then r:setSyncWifiMode(a.wifi) end
  if a.interval then r:setSyncInterval(a.interval) end
 end
 if p.display then
  local a=p.display;local D=require("device");local power=D:getPowerDevice();local UI=require("ui/uimanager");local E=require("ui/event")
  if a.night~=nil then UI:sendEvent(E:new("SetNightMode",a.night)) end
  if a.light~=nil and D:hasFrontlight() and power.fl_max then UI:sendEvent(E:new("SetFlIntensity",math.floor(a.light*power.fl_max/100+.5))) end
  if a.warmth~=nil and D:hasNaturalLight() and power.fl_warmth_max then UI:sendEvent(E:new("SetFlWarmth",math.floor(a.warmth*power.fl_warmth_max/100+.5))) end
 end
  G_reader_settings:flush()
 return true
end
function M.undo(r)
 local p=G_reader_settings:readSetting("readerx_mode_previous_v1")
 if not p then return false end
 local book=G_reader_settings:readSetting("readerx_mode_previous_book_v1")
 if p.typography and book and (not r.ui.document or require("ffi/sha2").sha256(r.ui.document.file or "")~=book) then return false,"different book" end
 if not M.apply(r,p,true) then return false end
 G_reader_settings:delSetting("readerx_mode_previous_v1");G_reader_settings:delSetting("readerx_mode_previous_book_v1");G_reader_settings:flush();return true
end
function M.exportPath() return require("datastorage"):getDataDir().."/readerx-reading-profiles.json" end
function M.export(r)
 local path=M.exportPath();local json=require("json")
 local data=json.encode({version=1,profiles=M.load(r,true)})
 local lfs=require("libs/libkoreader-lfs");if lfs.symlinkattributes(path,"mode")=="link" or lfs.symlinkattributes(path..".part") then return false,"unsafe path" end
 local f,err=io.open(path..".part","wb");if not f then return false,err end
 local good=f:write(data);local closed=f:close()
 if not good or not closed then os.remove(path..".part");return false end
 local ok=os.rename(path..".part",path);return ok==true,path
end
function M.import(r)
 local f=io.open(M.exportPath(),"rb");if not f then return false end
 local s=f:read(512*1024+1) or "";f:close();if #s>512*1024 then return false end
 local ok,a=pcall(require("json").decode,s)
 if not ok or type(a)~="table" or a.version~=1 or type(a.profiles)~="table" or #a.profiles>M.MAX then return false end
 local all=M.load(r);local names={};for _,v in ipairs(all) do names[v.name]=true end
 local added=0
 for _,v in ipairs(a.profiles) do
  if type(v)=="table" then
   local name=require("readerxdevice").normalize(v.name);local p=M.normalize(v.profile,r,true)
   if name and p and not names[name] and #all<M.MAX then all[#all+1]={name=name,profile=p};names[name]=true;added=added+1 end
  end
 end
 G_reader_settings:saveSetting(M.KEY,all);G_reader_settings:flush();return true,added
end
return M
