-- Only for explicit silent receive. Rank the landing point in the current
-- document, not the timestamp. Never move behind the reader's current point.
local M={}
local function call(o,k,...)
 if o and type(o[k])=="function" then local ok,x,y=pcall(o[k],o,...);if ok then return x,y end end
end
local function number(v,lo,hi)
 v=tonumber(v);return v and v==v and v>=lo and v<=hi and v or nil
end
local function ratio(r)
 local p=type(r.position)=="table" and number(r.position.pctQ,0,1000000)
 return p and p/1000000 or number(r.percentage,0,1)
end
local function context(o)
 local ui=o.ui;local d=ui and ui.document
 if not d or not d.info then return end
 local pages=d.info.has_pages or ui.rolling and ui.rolling.view and ui.rolling.view.view_mode=="page"
 local max=pages and call(d,"getPageCount") or d.info.doc_height
 max=number(max,1,1e12);if not max then return end
 local current=pages and (d.info.has_pages and ui.paging and ui.paging.current_page or ui.rolling and ui.rolling.current_page)
     or (ui.rolling and ui.rolling.current_pos)
 current=number(current,pages and 1 or 0,max)
 if not current then return end
 return {doc=d,pages=pages,max=max,current=current,canonical=call(o,"getDocumentDigest")}
end
function M.choose(o,results)
 local c=context(o);if not c then return nil,"unavailable" end
 local best,seen
 for _,r in ipairs(results or {}) do
  if r.ok then
   local p,exact
   if c.canonical and r.document==c.canonical then
    if c.doc.info.has_pages then
     p=number(r.progress,1,c.max);if p and p%1~=0 then p=nil end
    elseif type(r.progress)=="string" and #r.progress>0 and #r.progress<=16384 and call(c.doc,"isXPointerInDocument",r.progress)==true then
     p=number(call(c.doc,c.pages and "getPageFromXPointer" or "getPosFromXPointer",r.progress),c.pages and 1 or 0,c.max)
    end
    exact=p~=nil
   end
   local fraction=ratio(r)
   if not p and fraction then
    p=math.max(c.pages and 1 or 0,math.min(c.max,math.floor(fraction*c.max)))
   end
   if p then
    seen=true
    if not best or p>best.point or (p==best.point and exact and not best.exact) then
     best={point=p,exact=exact,progress=r.progress,percentage=fraction,position=r.position,servers={r},
       readerx_target={kind=exact and (c.doc.info.has_pages and "page" or "xpointer") or (c.pages and "page" or "percent"),
       value=exact and (c.doc.info.has_pages and p or r.progress) or (c.pages and p or fraction*100)}}
    end
   end
  end
 end
 if not best then return nil,seen and "same" or "no_valid_position" end
 if best.point<=c.current then return nil,"not_ahead" end
 return best,"ahead",c.current
end
function M.apply(o,results)
 local target,why,before=M.choose(o,results)
 if not target then return why end
 -- Reuse the native apply wrapper so the pre-sync checkpoint is recorded.
 o:applyRemotePosition(target)
 local after=context(o)
 if not after or after.current<=before then return "not_applied" end
 local spread=after.pages and tonumber((call(after.doc,"getVisiblePageCount"))) or 1
 local tolerance=after.pages and math.max(0,(spread or 1)-1) or 1
 if after.current<target.point-tolerance then return "not_applied" end
 return "applied"
end
return M
