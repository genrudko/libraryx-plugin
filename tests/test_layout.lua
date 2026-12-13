package.path="readerx.koplugin/?.lua;"..package.path
local L=require("readerxlayout")
for _,size in ipairs{{600,800},{1236,1648},{1648,1236}} do
    local g=L.make(size[1],size[2],100)
    assert(g.header>g.font and g.footer>g.header)
    local z=L.zones(g,math.floor(g.w*.32),math.floor(g.w*.3))
    assert(z.left.x+z.left.w<z.center.x)
    assert(z.center.x+z.center.w<z.right.x)
end
local v=L.labels{title="Книга",author="Автор",progress=.0126,page=7,total=480,chapter="Глава 1",chapter_page=6,chapter_total=14,battery=98,clock="19:30",decimal_comma=true}
assert(v.header=="Книга • Автор" and v.left=="01,26%   7/480" and v.center=="[6/14] Глава 1" and v.right=="98%   19:30")
assert(L.progress(-1)==0 and L.progress(2)==1 and L.progress(0/0)==0)
print("ReaderX layout: PASS")
local a=L.make(1236,1648,100,{top_edge=7,bottom_edge=12,top_gap=0,bottom_gap=4})
assert(a.top_edge==14 and a.bottom_edge==25 and a.header==a.header_content+14 and a.footer==a.footer_content+25)
assert(a.top_gap==0 and a.bottom_gap==8)
assert(L.offset(0,nil)==0 and L.offset(-1,nil)==nil and L.offset(49,nil)==nil)
print("ReaderX independent spacing: PASS")
local t=L.chapterTicks({[1]={1,10,40,100},[2]={10,12,65,99},[3]={65}},100,1001,true)
assert(#t==5 and t[1].x==100 and t[1].depth==1 and t[2].x==120 and t[2].depth==2 and t[3].x==400 and t[4].x==650 and t[4].depth==2 and t[5].x==990)
assert(#L.chapterTicks({{1,10,40},{12,65}},100,1001,false)==2)
assert(#L.chapterTicks({},100,1001,true)==0)
assert(#L.chapterTicks({{20,21},{22}},100,10,true)==1) -- very narrow: all round to edge
print("ReaderX real chapter boundaries: PASS")
