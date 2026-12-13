package.path="./?.lua;"..package.path
local G=require("libraryxlayout")
local C=require("libraryxcatalog")
local N=require("libraryxnav")
local F=require("libraryxfilters")
local A=require("libraryxaliases")
for _,size in ipairs{{600,800},{1236,1648}} do
    for _,kind in ipairs{"catalog","books","mixed","choice"} do
        for _,mode in ipairs{"simple","metadata","tile"} do
            local g=G.make(size[1],size[2],kind,mode,nil,100)
            assert(g.cols==((mode=="tile" and kind~="choice") and 3 or 1))
            for i=1,g.capacity do
                local r=G.item(g,i)
                assert(r.x+r.w<=g.rail_x and r.y+r.h<=g.bottom)
                assert(G.hit(r,r.x+r.w/2,r.y+r.h/2))
                if i<g.capacity then
                    local t=G.item(g,i+1)
                    assert(t.x>=r.x+r.w or t.y>=r.y+r.h)
                end
            end
        end
    end
end
local books={{path="/a/x.fb2",series="Saga"},{path="/a/sub/y.fb2",series="Saga"},{path="/ab/z.fb2"}}
local dirs,files=C.folderRows(books,"/a")
assert(dirs.sub==1 and #files==1 and files[1]==books[1])
assert(#C.authorBooks(books).Saga==2)
assert(C.prefix("/a/x","/a") and not C.prefix("/ab/x","/a") and C.prefix("/a","/"))
local buckets=C.buckets({{name="Alpha",count=2},{name="Another",count=3}},function(s)return s:sub(1,1)end)
assert(buckets.A.count==5)
local state=N.normalize{version=1,frames={{route={kind="root"},query="search"},{route={kind="books",block=13},page=2,position=10},{route={kind="unknown"}}}}
assert(#state.frames==2 and state.frames[2].route.block==13 and state.frames[1].query=="search")
assert(#N.normalize{version=3,frames={}}.frames==0)
assert(F.language("rus")=="RU" and F.language("uk")=="UA" and F.language("")=="*")
local b={genres="2009\nsf",language="rus",format="FB2",scanned_at=12345}
assert(not F.genres(b)["2009"] and F.genres(b).sf and F.genres(b)["group:fiction"])
assert(F.matches(b,{text="2009",language="RU"}))
assert(not F.matches(b,{genres={sf=-1}}))
local now=os.time{year=2026,month=12,day=13,hour=15}
local midnight=os.time{year=2026,month=12,day=13,hour=0}
assert(not F.noveltyMatches({filemtime=midnight-7*86400},"last_7_days",now))
assert(F.noveltyMatches({filemtime=midnight-7*86400+1},"last_7_days",now))
assert(F.noveltyMatches({filemtime=midnight-8*86400},"last_14_days",now))
local alias=A.parse(" A. Writer = Canonical, Name\ninvalid\nx=y=z\n")
assert(alias["a writer"]=="Canonical. Name" and not alias.x)
assert(A.apply({"A, Writer","A. Writer"},alias)[1]=="Canonical. Name")
assert(#A.apply({"A, Writer","A. Writer"},alias)==1)
local dup={{id=1,authors="A. Writer",title="Title",filemtime=1},{id=2,authors="A Writer",title="Title",filemtime=2},{id=3,authors="A Writer",title="Title",filemtime=2}}
local kept=F.hideDuplicates(dup)
assert(#kept==2 and kept[1].id==2 and kept[2].id==3)
print("test_catalog_parity: PASS")
