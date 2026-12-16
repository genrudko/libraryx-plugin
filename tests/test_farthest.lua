local root=arg[0]:match("^(.*)/tests/") or "."
local F=dofile(root.."/readerx.koplugin/readerxfarthest.lua")
local d={info={has_pages=false,doc_height=10000}}
function d:getPageCount()return 100 end
function d:isXPointerInDocument(x)return x:match("^p%d+$")~=nil end
function d:getPageFromXPointer(x)return tonumber(x:sub(2))end
function d:getPosFromXPointer(x)return tonumber(x:sub(2))*100 end
local o={ui={document=d,rolling={current_page=20,current_pos=2000,view={view_mode="page"}}}}
function o:getDocumentDigest()return "same"end
function o:applyRemotePosition(g)
 local x=g.readerx_target;self.applied=x
 if x.kind=="xpointer"then self.ui.rolling.current_page=d:getPageFromXPointer(x.value)
 elseif x.kind=="page"then if d.info.has_pages then self.ui.paging.current_page=x.value else self.ui.rolling.current_page=x.value end
 elseif x.kind=="percent"then self.ui.rolling.current_pos=x.value*100 end
end
local function r(doc,progress,pct,time,pos)return{ok=true,document=doc,progress=progress,percentage=pct,timestamp=time,position=pos}end
assert(F.apply(o,{r("same","p70",.40,1),r("same","p30",.95,999)})=="applied")
assert(o.applied.kind=="xpointer" and o.applied.value=="p70")
assert(F.apply(o,{r("same","p30",.99,999)})=="not_ahead")
assert(o.ui.rolling.current_page==70)
assert(F.apply(o,{r("other","bad",.84,1),r("same","bad",.99,1,{pctQ=850000})})=="applied")
assert(o.applied.kind=="page" and o.applied.value==85)
assert(F.apply(o,{r("same","bad",0/0,1),r("other","bad",2,1)})=="no_valid_position")
assert(F.apply(o,{r("same","p101",nil,2)})=="no_valid_position")
assert(F.apply(o,{{ok=false,document="same",progress="p100",percentage=1}})=="no_valid_position")
o.ui.rolling.view.view_mode="scroll"
o.ui.rolling.current_pos=5000
assert(F.apply(o,{r("other","bad",.721234,0)})=="applied")
assert(o.applied.kind=="percent" and math.abs(o.applied.value-72.1234)<.00001)
d.info.has_pages=true;o.ui.paging={current_page=5}
assert(F.apply(o,{r("same","12",.95,999),r("same",90,.01,1),r("same",100.5,nil,9999)})=="applied")
assert(o.ui.paging.current_page==90)
assert(F.apply(o,{r("same",40,.99,999)})=="not_ahead")
print("PASS farthest exact XPointer, timestamp independence, validated aliases, no rollback, invalid records, scroll and PDF page")
