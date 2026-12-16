local root=arg[0]:match("^(.*)/tests/") or "."
local M=dofile(root.."/readerx.koplugin/readerxmenu.lua")
local a={id="a",separator=true}
local b={id="b"}
local x={id="readerx",new=true,sorting_hint="tools"}
local tools={id="tools",a,b,x};local nav={id="navi",{id="go_to"}}
local class={setUpdateItemTable=function(self) self.tab_item_table={nav,tools};return true end}
local menu=setmetatable({},{__index=class})
local detach=assert(M.attach(menu))
assert(menu:setUpdateItemTable())
assert(tools[1]==x and tools[2]==a and tools[3]==b and a.separator)
menu:setUpdateItemTable();assert(#tools==3 and tools[1]==x)
x.new=nil;tools[1],tools[2],tools[3]=a,b,x
menu:setUpdateItemTable();assert(tools[3]==x)
tools[3]=nil;menu:setUpdateItemTable();assert(#tools==2)
nav[2]=x;menu:setUpdateItemTable();assert(nav[2]==x)
detach();assert(rawget(menu,"setUpdateItemTable")==nil)
assert(class.setUpdateItemTable==menu.setUpdateItemTable)
print("PASS menu priority, order and separators, no duplicates, explicit placement and disabled items, instance-only detach")

local calls=0
local flat={["KOMenu:menu_buttons"]={},tools={icon="tools"},custom={nested={a=1}}}
local destructive={menu_items=flat,setUpdateItemTable=function(self)
    assert(self.menu_items["KOMenu:menu_buttons"] and self.menu_items.tools.icon=="tools")
    assert(self.menu_items.custom.nested.a==1)
    calls=calls+1
    self.menu_items["KOMenu:menu_buttons"]=nil
    self.menu_items.tools.icon="changed"
    self.menu_items.custom.nested.a=2
    self.tab_item_table={{id="tools",{id="a"},{id="readerx",new=true,sorting_hint="tools"}}}
end}
local restore=assert(M.attach(destructive))
for i=1,3 do
    destructive:setUpdateItemTable()
    assert(destructive.tab_item_table[1][1].id=="readerx")
end
assert(calls==3);restore()
print("PASS destructive native menu rebuild uses independent original seed")
