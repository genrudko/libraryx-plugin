local F=require("libraryxfilters")
local now=1700000000
local books={
 {title="Alpha",path="/a/1.fb2",authors="A\nB",genres="sf\nfantasy",language="ru",format="fb2",series="Saga",filemtime=now,added_at=now,percent_finished=.5,last_read_at=now},
 {title="Alpha",path="/a/2.epub",authors="A",genres="sf",language="en",format="epub",filemtime=now-2*86400},
 {title="Beta",path="/b/3.fb2.zip",authors="C",genres="history",language="ru",format="zip",filemtime=now-40*86400},
}
assert(#F.apply(books,{})==3)
local state=F.normalize({language="ru",genres={sf=1,history=-1},format="fb2",junk=true})
assert(#F.apply(books,state,nil,now)==1)
assert(F.apply(books,state,nil,now)[1]==books[1])
assert(#F.apply(books,{language="RU"},"language",now)==3)
assert(#F.apply(books,{genres={fantasy=-1}},nil,now)==2)
assert(#F.apply(books,{format="FB2.ZIP"},nil,now)==1)
assert(#F.apply(books,{status="started_books"},nil,now)==1)
assert(#F.apply(books,{status="unopened_books"},nil,now)==2)
assert(#F.apply(books,{text="HISTORY"},nil,now)==1)
assert(#F.apply(books,{novelty="last_7_days"},nil,now)==2)
assert(F.counts(books,"genres").sf==2)
assert(F.counts(books,"language").RU==2)
local s=F.summary(books)
assert(s.books==3 and F.countKeys(s.titles)==2 and s.titles.Alpha==2)
assert(s.authors.A==2 and s.authors.B==1 and s.series.Saga==1 and s.folders["/a"]==2)
assert(not F.active(F.normalize({genres={bad=0},status="nope",novelty="nope"})))
print("test_catalog_filters: PASS")
