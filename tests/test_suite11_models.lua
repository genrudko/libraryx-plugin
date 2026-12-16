local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"));package.path=root.."/readerx.koplugin/?.lua;"..package.path
local B=require("readerxbars");local L=require("readerxlayout");local M=require("readerxmodes");local A=require("readerxactions");local J=require("readerxsyncjournal")
local c=B.normalize({version=1,header=false,ruler=false,status=false,upper={{"title","title","unknown"},{"title","author"},{}}})
assert(#c.upper[1]==1 and c.upper[2][1]=="author")
local g=B.geometry(L.make(600,800,100,{}),c);assert(g.header==0 and g.footer==0)
for _,flags in ipairs{{true,true,true},{false,true,false},{false,false,true}}do
 local slots=B.slots(600,8,flags,5);local prev=0
 for i=1,3 do if slots[i] then assert(slots[i].x>=prev and slots[i].x+slots[i].w<=600);prev=slots[i].x+slots[i].w end end
end
assert(B.value("book_time",{total=100,page=25},function(n)return n end)==75)
local p=M.normalize({version=1,display={night=true},energy={interval=20},layout={scale=999,enabled=false}},nil,true)
assert(not p.display and not p.energy and p.layout.enabled==false and p.layout.scale==nil)
local s=A.normalizeSteps({"hide_bars","invalid","energy_push","sleep","font_plus"});assert(#s==3 and s[3]=="sleep")
local journal=J.normalize({version=1,history={{key=string.rep("x",64),ts=1,state="sent",percent=2},{key="bad",ts=1,state="sent"}},checkpoints={{key=string.rep("x",64),id="a",ts=2,state="applied",location={kind="page",value=-1}}}})
assert(#journal.history==1 and journal.history[1].percent==nil and #journal.checkpoints==0)
print("PASS bars, slot bounds, time calculation, portable profile filtering, sequence terminal rules, journal validation")
