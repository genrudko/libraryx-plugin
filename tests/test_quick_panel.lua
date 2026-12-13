local ROOT=arg[0]:match('^(.*)/tests/') or '.'
local M=dofile(ROOT..'/readerx.koplugin/zones/quick_panel_model.lua')
local d=M.default()
assert(#d.slots==10 and #M.rows(d)==1 and #M.rows(d)[1]==5)
assert(d.slots[1]=="previous_chapter" and d.slots[3]=="recent_books" and d.slots[5]=="rotate_right")
local v=M.replace(d,8,"bookmarks")
assert(v.slots[8]=="bookmarks" and d.slots[8]=="none")
assert(#M.rows(v)==2 and M.rows(v)[2][1].slot==8)
assert(M.replace(v,11,"library")==nil and M.replace(v,4,"arbitrary")==nil)
local empty={version=2,slots={}}
assert(M.rows(empty)[1][1].action=="library")
local old={version=1,rows={{"next_page","library"},{"table_of_contents","visual_styles"}}}
local converted,extra=M.fromLegacy(old)
assert(converted.slots[4]=="visual_styles" and extra==0 and old.rows[2][2]=="visual_styles")
for _,size in ipairs{{600,800},{1236,1648},{1648,1236}} do
 local w,h=size[1],size[2]
 for _,p in ipairs{{x=5,y=5},{x=w-5,y=h-5},{x=w/2,y=h/2}} do
  local g=M.geometry(w,h,M.rows(v),p)
  assert(g.x>=0 and g.y>=0 and g.x+g.w<=w and g.y+g.h<=h)
  assert(#g.cells==6 and g.w==g.cell*5 and g.h==g.cell*2)
  for _,c in ipairs(g.cells) do assert(c.x>=g.x and c.x+c.w<=g.x+g.w and c.y>=g.y and c.y+c.h<=g.y+g.h) end
 end
end
print("ReaderX fixed-slot model, migration, fallback and geometry PASS")
