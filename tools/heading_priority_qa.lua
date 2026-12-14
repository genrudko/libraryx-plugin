return function(r,base)
 local UI=require("ui/uimanager")
 UI:scheduleIn(1,function()
 local f=assert(io.open(base.."/roman-break.log","w"))
 local ok,err=xpcall(function()
 local s=r.styles;local doc=r.ui.document
 local paths={"/FictionBook/body/section[2]/title/p/text().0","/FictionBook/body/section[2]/section[1]/title/p/text().0","/FictionBook/body/section[2]/section[2]/title/p/text().0","/FictionBook/body/section[3]/title/p/text().0","/FictionBook/body/section[3]/section/title/p/text().0"}
 local function pages()local a={} for i,x in ipairs(paths)do assert(doc:isXPointerInDocument(x),x);a[i]=doc:getPageFromXPointer(x)end return table.concat(a,",")end
 local p=assert(s.styles.set(s.styles.DEFAULT,"heading","page_start","grouped"))
 local old=s.styles.css
 assert(s:_set_live(p))
 local o=s.original_getter
 local base=o(s.style_tweak) or ""
 local function check(grouped,mode)
    local a={}
    for i,x in ipairs(paths)do a[i]=doc:getPageFromXPointer(x)end
    if grouped then assert(a[1]==a[2] and a[3]>a[2] and a[4]>a[3] and a[4]==a[5],table.concat(a,",")) end
    if mode=="always" and r.ui.typeset.block_rendering_mode~=0 then assert(a[1]<a[2] and a[2]<a[3] and a[3]<a[4] and a[4]<a[5],table.concat(a,","))end
    return table.concat(a,",")
 end
 for mode=0,3 do
   r.ui.typeset:setBlockRenderingMode(mode)
   for _,native in ipairs{"","title {page-break-before: always !important;}","title {page-break-before: auto !important;}","* {page-break-before: auto !important; page-break-after: auto !important;}","section > title + section > title {page-break-before: always !important;}"} do
     s.original_getter=function()return base.."\n"..native end
     assert(s:_set_live(p))
     f:write("PASS mode=",mode," grouped ",native," ",check(true),"\n")
     assert(s:_set_live(assert(s.styles.set(p,"heading","page_start","always"))))
     f:write(mode==0 and "OBSERVED legacy mode=" or "PASS mode=",mode," always ",native," ",check(false,"always"),"\n");f:flush()
   end
 end
 s.original_getter=o
 r.ui.typeset:setBlockRenderingMode(2)
 assert(s:settingsApply("heading","page_start","grouped")~=false)
 assert(s:_commit("global"))
 assert(s.persisted.heading.page_start=="grouped" and not s.preview_active)
 f:write("PASS actual global profile saved and verified: grouped\n")
 assert(s:_set_live(p))
 assert(s:_set_live(nil))
 assert(s.style_tweak:getCssText()==o(s.style_tweak),"native CSS not restored")
 f:write("PASS native CSS preserved on reset\n")
 end,debug.traceback)
 if not ok then f:write("FAIL ",err,"\n")end;f:close();UI:quit(ok and 0 or 1)
 end)
end
