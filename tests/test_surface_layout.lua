local L=require("libraryxlayout")
for _,size in ipairs{{600,800},{1236,1648},{1648,1236},{800,600},{1080,2400},{360,640}} do
    for _,mode in ipairs{"metadata","simple","tile"} do
        for _,d in ipairs{"auto",3,5,10} do
            local g=L.make(size[1],size[2],"books",mode,d,100,false)
            assert(g.capacity>=1 and g.row_h>0)
            for i=1,g.capacity do
                local r=L.item(g,i)
                assert(r.x>=0 and r.y>=g.top and r.x+r.w<=size[1] and r.y+r.h<=g.bottom)
                assert(L.hit(r,r.x,r.y) and not L.hit(r,r.x+r.w,r.y))
            end
            local p,n,f,last=L.page(10001,g.capacity,99999)
            assert(p==n and last==10001 and f<=last)
            local p0,n0,f0,l0=L.page(0,g.capacity,4)
            assert(p0==1 and n0==1 and f0==1 and l0==0)
            if mode=="tile" then assert(g.cols>=2) end
        end
    end
end
local g=L.make(600,800,"books","metadata",5,100,false)
assert(g.rows==5 and g.cols==1)
local p,n,f,last=L.page(12,g.capacity,3)
assert(p==3 and n==3 and f==11 and last==12)
local p2,n2,f2,last2=L.page(12,g.capacity,0)
assert(p2==1 and f2==1 and last2==5)
-- Matched reference geometry, Android status bar intentionally excluded.
local root=L.make(600,800,"catalog","metadata",nil,100,true)
assert(root.rows==8 and root.rail==74 and root.rail_x==520)
assert(root.content_x==11 and root.content_w==502)
assert(root.footer_y==724 and root.panel_bottom==719)
local metadata=L.make(600,800,"books","metadata",nil,100,false)
assert(metadata.rows==5 and metadata.row_h==126)
local simple=L.make(600,800,"books","simple",nil,100,false)
assert(simple.rows==8 and simple.row_h==79)
local tile=L.make(600,800,"books","tile",nil,100,false)
assert(tile.cols==3 and tile.rows==2)
local pw=L.make(1236,1648,"books","metadata",nil,100,false)
assert(pw.rows==metadata.rows and pw.rail_x/pw.w>.86 and pw.rail_x/pw.w<.88)
print("test_surface_layout: PASS")
