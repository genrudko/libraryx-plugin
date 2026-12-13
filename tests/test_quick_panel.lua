local ROOT=arg[0]:match('^(.*)/tests/') or '.'
local M=dofile(ROOT..'/readerx.koplugin/zones/quick_panel_model.lua')
local d=M.default()
assert(d.version==3 and #d.rows==2 and #M.rows(d)==1 and #M.rows(d)[1]==5)
assert(d.rows[1][1]=="previous_chapter" and d.rows[1][3]=="recent_books" and d.rows[1][5]=="rotate_right")
local v=M.replace(d,2,3,"bookmarks")
assert(v.rows[2][3]=="bookmarks" and d.rows[2][3]=="none")
assert(#M.rows(v)==2 and M.rows(v)[2][1].slot==8)
assert(M.replace(v,11,"library")==nil and M.replace(v,1,4,"arbitrary")==nil)
local empty={version=3,rows={{"none"}}}
assert(M.rows(empty)[1][1].action=="library")
local v2=M.normalize{version=2,slots={"previous_chapter","none","library","rotate_left","rotate_right","font_bigger","none","bookmarks","none","none"}}
assert(v2.rows[1][2]=="none" and v2.rows[2][3]=="bookmarks")
local old={version=1,rows={{"next_page","library"},{"table_of_contents","visual_styles"}}}
local converted,extra=M.fromLegacy(old)
assert(converted.rows[1][4]=="visual_styles" and extra==0 and old.rows[2][2]=="visual_styles")
local custom=M.addRow(v)
custom=M.addCell(custom,3);custom=M.replace(custom,3,2,"wifi_toggle")
assert(#custom.rows==3 and #custom.rows[3]==2 and custom.rows[3][2]=="wifi_toggle")
custom=M.move(custom,3,2,-1)
assert(custom.rows[3][1]=="wifi_toggle" and custom.rows[3][2]=="none")
custom=M.removeCell(custom,3,2)
assert(#custom.rows[3]==1)
custom=M.removeRow(custom,3)
assert(#custom.rows==2)
local all=M.default()
for i=1,3 do all=assert(M.addRow(all)) end
assert(M.addRow(all)==nil)
for r=1,5 do while #all.rows[r]<6 do all=assert(M.addCell(all,r)) end;assert(M.addCell(all,r)==nil) end
all=M.set(all,"keep_empty",true)
all=M.set(all,"align","right")
all=M.set(all,"anchor","bottom")
all=M.set(all,"size",90)
all=M.set(all,"icon",70)
assert(#M.rows(all,true)==5 and #M.rows(all,true)[5]==6)
for _,size in ipairs{{600,800},{1236,1648},{1648,1236},{320,480}} do
 local w,h=size[1],size[2]
 for _,p in ipairs{{x=5,y=5},{x=w-5,y=h-5},{x=w/2,y=h/2}} do
  for _,cfg in ipairs{v,all} do
   local rows=M.rows(cfg,true);local g=M.geometry(w,h,rows,p,cfg)
   assert(g.x>=0 and g.y>=0 and g.x+g.w<=w and g.y+g.h<=h)
   assert(g.icon<=g.cell)
   for _,c in ipairs(g.cells) do assert(c.x>=g.x and c.x+c.w<=g.x+g.w and c.y>=g.y and c.y+c.h<=g.y+g.h) end
  end
 end
end
for _,a in ipairs(M.actions) do for _,suffix in ipairs{".svg","-disabled.svg"} do
 local f=assert(io.open(ROOT.."/readerx.koplugin/zones/icons/"..a..suffix));f:close()
end end
print("ReaderX customizable model, v2 migration, row edits, geometry and icon assets PASS")
