-- Optional E Ink bar composer; the absent configuration retains beta.21.
local M={}
M.fields={
 {"title","Название","Title"},{"author","Автор","Author"},{"series","Серия","Series"},
 {"chapter","Глава","Chapter"},{"chapter_pages","Страницы главы","Chapter pages"},
 {"percent","Процент книги","Book percent"},{"pages","Страницы книги","Book pages"},
 {"chapter_time","До конца главы","Chapter time left"},{"book_time","До конца книги","Book time left"},
 {"pace","Темп: на страницу","Time per page"},{"clock","Часы","Clock"},{"battery","Батарея","Battery"},
 {"wifi","Wi-Fi","Wi-Fi"},{"sync","Синхронизация","Sync"},
}
local allowed={}
for _,f in ipairs(M.fields) do allowed[f[1]]=f end
local sep={dot=" · ",space="  ",bar=" | ",dash=" — "}
function M.default()
 return {version=1,header=true,ruler=true,status=true,separator="dot",
  upper={{},{"title","author"},{}},lower={{"percent","pages","sync"},{"chapter_pages","chapter"},{"wifi","battery","clock"}}}
end
function M.label(id,ru) local f=allowed[id];return f and f[ru and 2 or 3] or id end
function M.normalize(raw)
 local d=M.default()
 if type(raw)~="table" or raw.version~=1 then return d end
 for _,k in ipairs{"header","ruler","status"} do d[k]=raw[k]~=false end
 if sep[raw.separator] then d.separator=raw.separator end
 for _,band in ipairs{"upper","lower"} do
  if type(raw[band])=="table" then
   local seen={};d[band]={{},{},{}}
   for i=1,3 do
    local source=raw[band][i]
    if type(source)=="table" then
     for j=1,math.min(#source,14) do
      local x=source[j]
      if allowed[x] and not seen[x] and #d[band][i]<6 then
       d[band][i][#d[band][i]+1]=x;seen[x]=true
      end
     end
    end
   end
  end
 end
 return d
end
function M.geometry(g,config)
 if not config then return g end
 g.header_visible=config.header;g.ruler_visible=config.ruler;g.status_visible=config.status
 if not config.header then g.header=0;g.header_content=0;g.top_edge=0 end
 if not config.ruler then g.text_y=0;g.footer_content=math.max(g.px(18),g.font+g.px(5)) end
 if not config.status then g.footer_content=config.ruler and g.px(20) or 0 end
 if not config.status and not config.ruler then g.bottom_edge=0 end
 g.footer=g.footer_content+g.bottom_edge
 return g
end
function M.value(id,d,remaining)
 if id=="title" then return d.title elseif id=="author" then return d.author elseif id=="series" then return d.series
 elseif id=="chapter" then return d.chapter
 elseif id=="chapter_pages" and d.chapter_page and d.chapter_total then return "["..d.chapter_page.."/"..d.chapter_total.."]"
 elseif id=="percent" then
  local s=string.format("%05.2f%%",math.max(0,math.min(1,d.progress or 0))*100)
  return d.decimal_comma and s:gsub("%.",",") or s
 elseif id=="pages" and d.page and d.total then return d.page.."/"..d.total
 elseif id=="clock" then return d.clock
 elseif id=="battery" and d.battery then return tostring(d.battery).."%"
 elseif id=="chapter_time" or id=="book_time" or id=="pace" then
  local count=id=="pace" and 1 or id=="book_time" and d.total and d.page and math.max(0,d.total-d.page)
   or id=="chapter_time" and d.chapter_total and d.chapter_page and math.max(0,d.chapter_total-d.chapter_page)
  if type(count)=="number" and remaining then return remaining(count) end
 end
end
-- Stable non-overlapping groups: reclaim the whole span for a lone group.
function M.slots(width,margin,active,gap)
 local out={};local n=0
 for i=1,3 do if active[i] then n=n+1 end end
 if n==0 then return out end
 local avail=math.max(0,width-2*margin-(n-1)*gap)
 local x=margin;local remaining=avail
 for i=1,3 do if active[i] then
  local w=math.floor(remaining/n);out[i]={x=x,w=w}
  x=x+w+gap;remaining=remaining-w;n=n-1
 end end
 return out
end
function M.render(r,bb,x,y,g,band,data)
 local cfg=r.bars;local groups=cfg[band];local chunks,active={},{}
 local function timeleft(n)
  local s=r.ui.statistics
  if not s or type(s.getTimeForPages)~="function" or type(s.avg_time)~="number" or s.avg_time<=0 then return end
  local ok,value=pcall(s.getTimeForPages,s,n)
  if ok and type(value)=="string" then return value end
 end
 local function clean(v)
  if type(v)=="table" then local a={};for _,s in ipairs(v) do if type(s)=="string" then a[#a+1]=s end end;v=table.concat(a,", ") end
  if type(v)=="string" then return v:gsub("[%c]"," "):gsub("^%s+",""):gsub("%s+$","") end
 end
 for i,group in ipairs(groups) do
  local c={};chunks[i]=c;local text={}
  local function flush()
   if #text>0 then c[#c+1]={text=table.concat(text,sep[cfg.separator])};text={} end
  end
  for _,id in ipairs(group) do
   if id=="wifi" or id=="sync" then
    local name=id=="wifi" and r:wifiState() or id=="sync" and r:syncState()
    if name then local icon=r:statusIcon("bars_"..band.."_"..id,name,g);if icon then flush();c[#c+1]={icon=icon} end end
   else
    local value=clean(M.value(id,data,timeleft))
    if value and value~="" then text[#text+1]=value end
   end
  end
  flush();active[i]=#c>0
 end
 local slots=M.slots(g.w,band=="upper" and g.px(24) or g.margin,active,g.px(6))
 local gap=g.px(3)
 local h=band=="upper" and g.header_content or g.footer_content-g.text_y
 for i=1,3 do
  local slot=slots[i]
  if slot then
   local remaining=slot.w-(#chunks[i]-1)*gap;local count=0
   for _,c in ipairs(chunks[i]) do if c.icon then remaining=remaining-c.icon:getSize().w else count=count+1 end end
   local total=0;local widgets={}
   for j,c in ipairs(chunks[i]) do
    local w=c.icon
    if not w and count>0 and remaining>0 then
     local budget=math.max(1,math.floor(remaining/count))
     w=r:widget("bars_"..band..i.."_"..j,c.text,budget,g)
     remaining=remaining-w:getSize().w;count=count-1
    end
    if w and total+w:getSize().w<=slot.w then
     widgets[#widgets+1]=w;total=total+w:getSize().w+gap
    end
   end
   total=math.max(0,total-gap)
   local xx=slot.x+(i==3 and math.max(0,slot.w-total) or i==2 and math.max(0,math.floor((slot.w-total)/2)) or 0)
   for _,w in ipairs(widgets) do
    local sz=w:getSize()
    if xx+sz.w<=slot.x+slot.w then w:paintTo(bb,x+xx,y+math.max(0,math.floor((h-sz.h)/2))) end
    xx=xx+sz.w+gap
   end
  end
 end
end
return M
