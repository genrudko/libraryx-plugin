-- Flexible rows, retained empty positions, explicit edits only.
local M={MAX_ROWS=5,MAX_COLUMNS=6}
M.actions={
 "previous_chapter","next_chapter","recent_books","rotate_left","rotate_right","rotate_180",
 "previous_page","next_page","table_of_contents","bookmarks","library",
 "reading_settings","book_status","visual_styles","main_menu","history_back","history_forward",
 "bookmark_toggle","bookmark_previous","bookmark_next","text_search","go_to_page",
 "night_mode","energy_sync_progress","energy_sync_pull","sync_settings","backup_settings",
 "first_page","last_page","skim","book_map","book_info","book_description","dictionary",
 "frontlight","light_toggle","wifi_toggle","full_refresh","font_bigger","font_smaller",
 "orientation","edit_panel","readerx_settings","deluxe_push","deluxe_pull","deluxe_auto",
 "reading_modes","current_series","native_slot_1","native_slot_2","native_slot_3","native_slot_4","macro_1","macro_2","macro_3","macro_4",
}
local allowed={none=true}
for _,a in ipairs(M.actions) do allowed[a]=true end
local function int(n,lo,hi,d)
 if type(n)~="number" or n~=n then return d end
 return math.max(lo,math.min(hi,math.floor(n+.5)))
end
local function choice(v,allowed,d) return allowed[v] and v or d end
function M.default()
 return {version=3,rows={{"previous_chapter","next_chapter","recent_books","rotate_left","rotate_right"},
 {"none","none","none","none","none"}},size=70,icon=49,align="center",anchor="tap",keep_empty=false}
end
function M.normalize(v)
 if type(v)~="table" then return M.default() end
 if v.version==2 and type(v.slots)=="table" then
  local a,b={},{}
  for i=1,5 do a[i]=v.slots[i] or "none";b[i]=v.slots[i+5] or "none" end
  v={version=3,rows={a,b}}
 end
 if v.version~=3 or type(v.rows)~="table" then return M.default() end
 local r={version=3,rows={},size=int(v.size,42,90,70),icon=int(v.icon,32,70,49),
  align=choice(v.align,{left=true,center=true,right=true},"center"),
  anchor=choice(v.anchor,{tap=true,top=true,center=true,bottom=true},"tap"),keep_empty=v.keep_empty==true}
 for i=1,math.min(M.MAX_ROWS,#v.rows) do
  local row=v.rows[i]
  if type(row)=="table" then
   local out={}
   for j=1,math.min(M.MAX_COLUMNS,#row) do out[j]=allowed[row[j]] and row[j] or "none" end
   if #out==0 then out[1]="none" end
   r.rows[#r.rows+1]=out
  end
 end
 if #r.rows==0 then r.rows={{"none"}} end
 return r
end
function M.replace(v,r,c,a)
 local n=M.normalize(v)
 -- Old flat-position callers remain supported, but saved schema is rows.
 if a==nil then
  a=c;local flat=r
  for i,row in ipairs(n.rows) do
   if flat<=#row then r,c=i,flat;break end
   flat=flat-#row
  end
 end
 if not allowed[a] or not n.rows[r] or not n.rows[r][c] then return nil end
 n.rows[r][c]=a;return n
end
function M.move(v,r,c,delta)
 local n=M.normalize(v)
 local slots={};local idx
 for i,row in ipairs(n.rows) do for j in ipairs(row) do
  slots[#slots+1]={i,j};if r==i and c==j then idx=#slots end
 end end
 local dest=idx and slots[idx+delta]
 if not dest then return nil end
 local dr,dc=dest[1],dest[2]
 n.rows[r][c],n.rows[dr][dc]=n.rows[dr][dc],n.rows[r][c]
 return n
end
function M.addRow(v)
 local n=M.normalize(v);if #n.rows>=M.MAX_ROWS then return nil end
 n.rows[#n.rows+1]={"none"};return n
end
function M.removeRow(v,r)
 local n=M.normalize(v);if #n.rows<=1 or not n.rows[r] then return nil end
 table.remove(n.rows,r);return n
end
function M.addCell(v,r)
 local n=M.normalize(v);local row=n.rows[r]
 if not row or #row>=M.MAX_COLUMNS then return nil end
 row[#row+1]="none";return n
end
function M.removeCell(v,r,c)
 local n=M.normalize(v);local row=n.rows[r]
 if not row or #row<=1 or not row[c] then return nil end
 table.remove(row,c);return n
end
function M.set(v,k,val)
 local n=M.normalize(v)
 if k=="size" or k=="icon" or k=="anchor" or k=="align" or k=="keep_empty" then n[k]=val end
 return M.normalize(n)
end
function M.fromLegacy(v)
 local n={version=3,rows={}};local count=0
 if type(v)=="table" and type(v.rows)=="table" then
  local row={}
  for _,source in ipairs(v.rows) do
   if type(source)=="table" then for _,a in ipairs(source) do
    if allowed[a] and a~="none" then
     count=count+1
     if count<=M.MAX_ROWS*M.MAX_COLUMNS then
      row[#row+1]=a
      if #row==M.MAX_COLUMNS then n.rows[#n.rows+1]=row;row={} end
     end
    end
   end end
  end
  if #row>0 then n.rows[#n.rows+1]=row end
 end
 return M.normalize(n),math.max(0,count-M.MAX_ROWS*M.MAX_COLUMNS)
end
function M.rows(v,edit)
 local n=M.normalize(v);local rows={};local count=0;local flat=0
 for ri,row in ipairs(n.rows) do
  local out={}
  for ci,a in ipairs(row) do
   flat=flat+1
   if edit or n.keep_empty or a~="none" then
    out[#out+1]={slot=flat,row=ri,col=ci,action=a}
    if a~="none" then count=count+1 end
   end
  end
  if #out>0 then rows[#rows+1]=out end
 end
 if count==0 and not edit then return {{{slot=0,action="library"}}} end
 return rows
end
local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
function M.geometry(w,h,rows,pos,config)
 local n=M.normalize(config)
 local unit=math.min(w,h)/600
 local function px(v) return math.max(1,math.floor(v*unit+.5)) end
 local pad=px(6)
 local cols=1;for _,r in ipairs(rows) do cols=math.max(cols,#r) end
 local cell=math.max(1,math.min(px(n.size),math.floor((w-2*pad)/cols),math.floor((h-2*pad)/math.max(1,#rows))))
 local pw,ph=cols*cell,#rows*cell
 local x,y=(w-pw)/2,px(90)
 if n.anchor=="center" then y=(h-ph)/2
 elseif n.anchor=="bottom" then y=h-ph-px(90)
 elseif n.anchor=="tap" and pos and type(pos.x)=="number" and type(pos.y)=="number" and pos.x>0 and pos.y>0 then
  x=pos.x-pw/2;y=pos.y
  if y-px(24)-ph-px(3)<0 then y=y+px(24) end
 end
 x=math.floor(clamp(x,pad,w-pw-pad));y=math.floor(clamp(y,pad,h-ph-pad))
 local cells={}
 for ri,row in ipairs(rows) do
  local start=x
  if n.align=="center" then start=start+math.floor((pw-#row*cell)/2)
  elseif n.align=="right" then start=start+pw-#row*cell end
  for ci,v in ipairs(row) do
   cells[#cells+1]={slot=v.slot,row=v.row,col=v.col,action=v.action,x=start+(ci-1)*cell,y=y+(ri-1)*cell,w=cell,h=cell}
  end
 end
 return {x=x,y=y,w=pw,h=ph,cell=cell,icon=math.max(1,math.floor(cell*n.icon/100+.5)),radius=px(7),border=px(1),cells=cells}
end
return M
