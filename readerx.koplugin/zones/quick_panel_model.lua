-- Fixed ten-slot panel, matching the AlReaderX 1.33 E-Ink layout.
-- Old CrossReader variable-row layout is preserved separately, not overwritten.
local M={}
M.actions={
 "previous_chapter","next_chapter","recent_books","rotate_left","rotate_right",
 "previous_page","next_page","table_of_contents","bookmarks","library",
 "reading_settings","book_status","visual_styles","main_menu","history_back","history_forward",
 "bookmark_toggle","bookmark_previous","bookmark_next","text_search","go_to_page",
 "night_mode","energy_sync_progress","sync_settings","backup_settings",
}
local allowed={none=true}
for _,a in ipairs(M.actions) do allowed[a]=true end
function M.default()
 return {version=2,slots={"previous_chapter","next_chapter","recent_books","rotate_left","rotate_right",
 "none","none","none","none","none"}}
end
function M.normalize(v)
 if type(v)~="table" or v.version~=2 or type(v.slots)~="table" then return M.default() end
 local r={version=2,slots={}}
 for i=1,10 do local a=v.slots[i];r.slots[i]=allowed[a] and a or "none" end
 return r
end
function M.replace(v,i,a)
 if type(i)~="number" or i%1~=0 or i<1 or i>10 or not allowed[a] then return nil end
 local r=M.normalize(v);r.slots[i]=a;return r
end
function M.fromLegacy(v)
 local r={version=2,slots={}};local count=0
 if type(v)=="table" and type(v.rows)=="table" then
  for _,row in ipairs(v.rows) do
   if type(row)=="table" then for _,a in ipairs(row) do
    if allowed[a] and a~="none" then count=count+1;if count<=10 then r.slots[count]=a end end
   end end
  end
 end
 return M.normalize(r),math.max(0,count-10)
end
function M.rows(v)
 local rows={{},{}}
 for i,a in ipairs(M.normalize(v).slots) do
  if a~="none" then local row=i<=5 and 1 or 2;rows[row][#rows[row]+1]={slot=i,action=a} end
 end
 if #rows[1]==0 then table.remove(rows,1) end
 if #rows[#rows]==0 then table.remove(rows,#rows) end
 if #rows==0 then rows={{{slot=0,action="library"}}} end
 return rows
end
local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
function M.geometry(w,h,rows,pos)
 local unit=math.min(w,h)/600
 local function px(n) return math.max(1,math.floor(n*unit+.5)) end
 local pad=px(6)
 local cols=1;for _,r in ipairs(rows) do cols=math.max(cols,#r) end
 local cell=math.min(px(70),math.floor((w-2*pad)/cols),math.floor((h-2*pad)/#rows))
 local pw,ph=cols*cell,#rows*cell
 local x,y
 if pos and type(pos.x)=="number" and type(pos.y)=="number" and pos.x>0 and pos.y>0 then
  x=pos.x-pw/2;y=pos.y
  if y-px(24)-ph-px(3)<0 then y=y+px(24) end
 else x=(w-pw)/2;y=px(90) end
 x=math.floor(clamp(x,pad,w-pw-pad));y=math.floor(clamp(y,pad,h-ph-pad))
 local cells={}
 for ri,row in ipairs(rows) do
  local start=x+math.floor((pw-#row*cell)/2)
  for ci,v in ipairs(row) do
   cells[#cells+1]={slot=v.slot,action=v.action,x=start+(ci-1)*cell,y=y+(ri-1)*cell,w=cell,h=cell}
  end
 end
 return {x=x,y=y,w=pw,h=ph,cell=cell,icon=math.min(px(34),math.floor(cell*.62)),
  radius=px(7),border=px(1),cells=cells}
end
return M
