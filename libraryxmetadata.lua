-- Bounded XML metadata reader, independent of book rendering.
-- No DTD resolution, network access, filesystem entity expansion or archive extraction.
local M={MAX_XML=4*1024*1024,MAX_ENTRIES=2048}
local function trim(s) return (tostring(s or ""):gsub("^%s+",""):gsub("%s+$","")) end
local function utf8(n)
    if not n or n<1 or n>0x10ffff or n>=0xd800 and n<=0xdfff then return "�" end
    if n<128 then return string.char(n) end
    if n<2048 then return string.char(192+math.floor(n/64),128+n%64) end
    if n<65536 then return string.char(224+math.floor(n/4096),128+math.floor(n/64)%64,128+n%64) end
    return string.char(240+math.floor(n/262144),128+math.floor(n/4096)%64,128+math.floor(n/64)%64,128+n%64)
end
local cp1252={0x20ac,0x81,0x201a,0x192,0x201e,0x2026,0x2020,0x2021,0x2c6,0x2030,0x160,0x2039,0x152,0x8d,0x17d,0x8f,0x90,0x2018,0x2019,0x201c,0x201d,0x2022,0x2013,0x2014,0x2dc,0x2122,0x161,0x203a,0x153,0x9d,0x17e,0x178}
local cp1251={0x402,0x403,0x201a,0x453,0x201e,0x2026,0x2020,0x2021,0x20ac,0x2030,0x409,0x2039,0x40a,0x40c,0x40b,0x40f,0x452,0x2018,0x2019,0x201c,0x201d,0x2022,0x2013,0x2014,0x98,0x2122,0x459,0x203a,0x45a,0x45c,0x45b,0x45f,0xa0,0x40e,0x45e,0x408,0xa4,0x490,0xa6,0xa7,0x401,0xa9,0x404,0xab,0xac,0xad,0xae,0x407,0xb0,0xb1,0x406,0x456,0x491,0xb5,0xb6,0xb7,0x451,0x2116,0x454,0xbb,0x458,0x405,0x455,0x457}
function M.decode(s)
    if s:sub(1,3)=="\239\187\191" then return s:sub(4) end
    local le=s:sub(1,2)=="\255\254" or s:sub(1,2)=="<\0"
    local be=s:sub(1,2)=="\254\255" or s:sub(1,2)=="\0<"
    if le or be then
        local i=s:sub(1,2)=="\255\254" or s:sub(1,2)=="\254\255"
        i=i and 3 or 1
        local out,chunk={},{}
        local function word(k) local a,b=s:byte(k,k+1);if not b then return nil end;return le and a+b*256 or a*256+b end
        while i<#s do
            local n=word(i);i=i+2
            if n>=0xd800 and n<=0xdbff then local l=word(i);if not l or l<0xdc00 or l>0xdfff then return nil,"invalid UTF-16" end;n=0x10000+(n-0xd800)*1024+l-0xdc00;i=i+2 end
            chunk[#chunk+1]=utf8(n)
            if #chunk>=2048 then out[#out+1]=table.concat(chunk);chunk={} end
        end
        out[#out+1]=table.concat(chunk)
        return table.concat(out)
    end
    local enc=s:sub(1,256):match('encoding%s*=%s*["\']([^"\']+)')
    enc=enc and enc:lower() or "utf-8"
    if enc=="utf-8" or enc=="utf8" or enc=="us-ascii" then return s end
    if enc=="windows-1251" or enc=="cp1251" then
        return (s:gsub("[\128-\255]",function(c) local n=c:byte();return utf8(n>=192 and n+848 or cp1251[n-127]) end))
    elseif enc=="windows-1252" or enc=="iso-8859-1" then
        return (s:gsub("[\128-\255]",function(c) local n=c:byte();return utf8(enc=="windows-1252" and cp1252[n-127] or n) end))
    end
    return nil,"unsupported encoding "..enc
end
local entities={amp="&",lt="<",gt=">",quot='"',apos="'"}
local function unescape(s)
    return (s:gsub("&([^;%s]+);",function(e)
        if entities[e] then return entities[e] end
        if e:sub(1,2)=="#x" then return utf8(tonumber(e:sub(3),16)) end
        if e:sub(1,1)=="#" then return utf8(tonumber(e:sub(2))) end
        return "&"..e..";"
    end))
end
local function localname(s) return s:match("([^:]+)$") end
-- Parse only requested metadata tree; stop at FB2 description or OPF metadata.
function M.xml(bytes,stop)
    if #bytes>M.MAX_XML then return nil,"metadata limit" end
    local s,err=M.decode(bytes);if not s then return nil,err end
    local root={name="#",children={},parts={}};local stack={root}
    local pos,nodes=1,0
    local function addtext(t) local v=stack[#stack];v.parts[#v.parts+1]=t end
    while pos<=#s do
        local a=s:find("<",pos,true)
        if not a then break end
        if a>pos then addtext(unescape(s:sub(pos,a-1))) end
        if s:sub(a,a+3)=="<!--" then
            local b=s:find("-->",a+4,true);if not b then return nil,"unterminated comment" end;pos=b+3
        elseif s:sub(a,a+8)=="<![CDATA[" then
            local b=s:find("]]>",a+9,true);if not b then return nil,"unterminated CDATA" end;addtext(s:sub(a+9,b-1));pos=b+3
        elseif s:sub(a,a+1)=="<?" then
            local b=s:find("?>",a+2,true);if not b then return nil,"unterminated PI" end;pos=b+2
        elseif s:sub(a,a+1)=="<!" then return nil,"DTD/declaration unsupported"
        else
            local b=a+1;local quote
            while b<=#s do
                local c=s:sub(b,b)
                if quote then if c==quote then quote=nil end
                elseif c=='"' or c=="'" then quote=c
                elseif c==">" then break end
                b=b+1
            end
            if b>#s then return nil,"incomplete XML" end
            local tag=s:sub(a+1,b-1);pos=b+1
            if tag:sub(1,1)=="/" then
                local name=tag:match("^/%s*([%w_:%.%-]+)%s*$")
                local v=stack[#stack]
                if #stack<=1 or name~=v.qname then return nil,"mismatched XML" end
                stack[#stack]=nil
                if stop and v.name==stop and #stack==2 and (stack[2].name=="FictionBook" or stack[2].name=="package") then v.rootattrs=stack[2].attrs;return v end
            else
                local name,rest=tag:match("^%s*([%w_:%.%-]+)(.*)$")
                if not name then return nil,"invalid tag" end
                local closed=rest:match("/%s*$")~=nil
                if closed then rest=rest:gsub("/%s*$","") end
                local attrs={}
                while trim(rest)~="" do
                    local k,q,val,tail=rest:match("^%s*([%w_:%.%-]+)%s*=%s*(['\"])(.-)%2(.*)$")
                    if not k then return nil,"invalid attribute" end
                    attrs[k]=unescape(val);rest=tail
                end
                local v={name=localname(name),qname=name,attrs=attrs,children={},parts={}}
                local parent=stack[#stack];parent.children[#parent.children+1]=v;parent.parts[#parent.parts+1]=v
                nodes=nodes+1
                if nodes>20000 or #stack>64 then return nil,"XML complexity limit" end
                if not closed then stack[#stack+1]=v elseif stop and v.name==stop and #stack==2 then v.rootattrs=stack[2].attrs;return v end
            end
        end
    end
    if stop then return nil,"missing "..stop end
    if #stack~=1 then return nil,"incomplete XML" end
    return root
end
local function children(n,key)
    local r={}
    for _,v in ipairs(n and n.children or {}) do if v.name==key then r[#r+1]=v end end
    return r
end
local function child(n,key) return children(n,key)[1] end
local function text(n)
    if not n then return "" end
    local out={}
    for _,v in ipairs(n.parts) do
        if type(v)=="string" then out[#out+1]=v else out[#out+1]=text(v);if v.name=="p" or v.name=="br" then out[#out+1]="\n" end end
    end
    return trim(table.concat(out))
end
local function value(n,k) return text(child(n,k)) end
local function nonempty(s) return s~="" and s or nil end
local function series_add(r,name,number,parent)
    name=trim(name)
    if name~="" then
        local full=parent and parent.." / "..name or name
        r[#r+1]={name=name,path=full,parent=parent,number=tonumber(number),number_text=nonempty(trim(number))}
        return full
    end
end
local function seq(n,r,parent)
    for _,v in ipairs(children(n,"sequence")) do
        local full=series_add(r,v.attrs.name,v.attrs.number,parent)
        if full then seq(v,r,full) end
    end
end
function M.fb2(bytes)
    local n,err=M.xml(bytes,"description");if not n then return nil,err end
    local t,p,d=child(n,"title-info"),child(n,"publish-info"),child(n,"document-info")
    if not t then return nil,"missing title-info" end
    local r={source="fb2",authors={},series={},genres={},title=nonempty(value(t,"book-title")),language=nonempty(value(t,"lang")),
        description=nonempty(value(t,"annotation")),date=nonempty(value(t,"date")),date_text=nonempty(value(t,"date")),publisher=nonempty(value(p,"publisher")),
        publication_year=nonempty(value(p,"year")),isbn=nonempty(value(p,"isbn")),identifier=nonempty(value(d,"id")),version=nonempty(value(d,"version"))}
    local date=child(t,"date");if date then r.date=nonempty(date.attrs.value or "") or r.date end
    for _,a in ipairs(children(t,"author")) do
        local v={first=value(a,"first-name"),middle=value(a,"middle-name"),last=value(a,"last-name"),nickname=value(a,"nickname")}
        v.name=trim(table.concat({v.last,v.first,v.middle}," "):gsub("%s+"," "))
        if v.name=="" then v.name=v.nickname end
        if v.name~="" then r.authors[#r.authors+1]=v end
    end
    for _,g in ipairs(children(t,"genre")) do local v=text(g);if v~="" then r.genres[#r.genres+1]=v end end
    seq(t,r.series);seq(p,r.series)
    return r
end
function M.epub(bytes)
    local n,err=M.xml(bytes,"metadata");if not n then return nil,err end
    local package_id=n.rootattrs and n.rootattrs["unique-identifier"]
    local r={source="epub",authors={},series={},genres={},title=nonempty(value(n,"title")),language=nonempty(value(n,"language")),
        description=nonempty(value(n,"description")),date=nonempty(value(n,"date")),publisher=nonempty(value(n,"publisher"))}
    if r.date then r.publication_year=r.date:match("^(%d%d%d%d)") end
    local refined,meta={},{}
    for _,v in ipairs(children(n,"meta")) do
        local a=v.attrs;local target=a.refines and a.refines:match("^#(.+)$")
        if target and a.property then refined[target]=refined[target] or {};refined[target][a.property]=text(v)
        elseif a.name then meta[a.name]=a.content end
    end
    for _,v in ipairs(children(n,"creator")) do
        local props=refined[v.attrs.id] or {};local role=props.role or v.attrs["opf:role"] or v.attrs.role
        if not role or role=="aut" then
            local name=text(v)
            if name~="" then r.authors[#r.authors+1]={name=name,file_as=props["file-as"] or v.attrs["opf:file-as"]} end
        end
    end
    for _,v in ipairs(children(n,"subject")) do local g=text(v);if g~="" then r.genres[#r.genres+1]=g end end
    for _,v in ipairs(children(n,"identifier")) do
        local id=text(v);local scheme=v.attrs["opf:scheme"] or v.attrs.scheme or ""
        if id~="" and (not r.identifier or v.attrs.id==package_id) then r.identifier=id end
        local typ=(refined[v.attrs.id] or {})["identifier-type"]
        if scheme:lower()=="isbn" or typ=="02" or typ=="15" or id:lower():match("^urn:isbn:") then r.isbn=id:gsub("^[Uu][Rr][Nn]:[Ii][Ss][Bb][Nn]:","") end
    end
    for _,v in ipairs(children(n,"meta")) do
        local a=v.attrs
        if a.property=="belongs-to-collection" then
            local p=refined[a.id] or {}
            if p["collection-type"]=="series" or not p["collection-type"] then series_add(r.series,text(v),p["group-position"]) end
        end
    end
    if meta["calibre:series"] then
        local exists=false
        for _,v in ipairs(r.series) do if v.path==meta["calibre:series"] then exists=true end end
        if not exists then series_add(r.series,meta["calibre:series"],meta["calibre:series_index"]) end
    end
    return r
end
-- libarchive is already shipped by KOReader. Read capped chunks, not
-- extractToMemory(entry), which allocates the entire uncompressed file.
local archive_lib
local function archive(path,wanted,fn,unique,prefix)
    local ffi=require("ffi")
    if not archive_lib then archive_lib=ffi.loadlib("archive","13");require("ffi/libarchive_h") end
    local lib=archive_lib
    local a=ffi.gc(lib.archive_read_new(),lib.archive_free)
    local e=ffi.gc(lib.archive_entry_new(),lib.archive_entry_free)
    lib.archive_read_support_format_all(a);lib.archive_read_support_filter_all(a)
    if lib.archive_read_open_filename(a,path,10240)~=0 then
        lib.archive_free(ffi.gc(a,nil));lib.archive_entry_free(ffi.gc(e,nil));return nil,"archive open failed" end
    local ok,result,err=pcall(function()
        local seen=0;local buf=ffi.new("char[?]",32768)
        local matched,result,err=0,nil,nil
        while true do
            local status=lib.archive_read_next_header2(a,e)
            if status==lib.ARCHIVE_EOF then break end
            if status~=lib.ARCHIVE_OK then return nil,"archive header read failed" end
            seen=seen+1;if seen>M.MAX_ENTRIES then return nil,"archive entry limit" end
            local name=ffi.string(lib.archive_entry_pathname(e))
            if unique and lib.archive_entry_filetype(e)==lib.AE_IFREG and name:lower():match("%.([^./]+)$") then
                local ext=name:lower():match("%.([^./]+)$")
                local other={epub=true,fb3=true,mobi=true,azw=true,azw3=true,html=true,htm=true,txt=true,pdf=true,rtf=true}
                if other[ext] then return nil,"multiple or mixed book members: native document mapping ambiguous" end
            end
            if lib.archive_entry_filetype(e)==lib.AE_IFREG and wanted(name) then
                matched=matched+1
                if matched>1 then return nil,"multiple FB2 members: native document mapping ambiguous" end
                local parts,size={},0
                local partial
                while size<M.MAX_XML do
                    local n=tonumber(lib.archive_read_data(a,buf,math.min(32768,M.MAX_XML-size)))
                    if n<0 then return nil,"archive read failed" end
                    if n==0 then break end
                    parts[#parts+1]=ffi.string(buf,n);size=size+n
                    if (unique or prefix) and (#parts%2==0) then
                        partial=fn(table.concat(parts),name)
                        if partial then break end
                    end
                end
                if partial then result,err=partial,nil else result,err=fn(table.concat(parts),name) end
                if not unique then return result,err end
            end
        end
        if matched>0 then return result,err end
        return nil,"metadata member missing"
    end)
    lib.archive_read_close(a)
    lib.archive_free(ffi.gc(a,nil));lib.archive_entry_free(ffi.gc(e,nil))
    if not ok then return nil,tostring(result) end
    return result,err
end
function M.read(path)
    local lower=path:lower()
    if lower:match("%.fb2$") then
        local f=io.open(path,"rb");if not f then return nil,"open failed" end
        local s=""
        local r,err
        repeat
            local chunk=f:read(math.min(65536,M.MAX_XML-#s))
            if not chunk or chunk=="" then break end
            s=s..chunk
            r,err=M.fb2(s)
            if r or err=="DTD/declaration unsupported" or err=="XML complexity limit" then break end
        until #s>=M.MAX_XML
        f:close()
        return r,err or (not r and "empty or incomplete FB2 metadata" or nil)
    elseif lower:match("%.epub3?$") then
        local opf,err=archive(path,function(n)return n=="META-INF/container.xml" end,function(s)
            local n,e=M.xml(s);if not n then return nil,e end
            local r=child(child(child(n,"container"),"rootfiles"),"rootfile")
            return r and r.attrs["full-path"]
        end)
        if not opf then return nil,err end
        return archive(path,function(n)return n==opf end,M.epub,false,true)
    elseif lower:match("%.zip$") or lower:match("%.fbz$") or lower:match("%.rar$") then
        return archive(path,function(n)return n:lower():match("%.fb2$") end,M.fb2,true)
    end
    return nil,"native-only"
end
function M.series(b)
    if b.series_list and #b.series_list>0 then
        local out={}
        for _,v in ipairs(b.series_list) do if v.visible~=false then out[#out+1]=v end end
        return out
    end
    if b.series and b.series~="" then return {{name=b.series,path=b.series,number=b.series_index}} end
    return {}
end
function M.seriesText(b)
    local out={}
    for _,v in ipairs(M.series(b)) do out[#out+1]=v.path..(v.number_text and " #"..v.number_text or v.number and " #"..v.number or "") end
    return table.concat(out,"; ")
end
-- Preserve native/custom display metadata; rich fields complement rather
-- than blindly replacing KOReader custom values.
function M.merge(book,r,opts)
    opts=opts or {}
    local custom=opts.custom or {}
    book.rich=r
    if not r then return book end
    for _,k in ipairs{"title","language","description"} do
        if r[k] and custom[k]==nil then book[k]=r[k] end
    end
    if #r.authors>0 and custom.authors==nil then
        book.authors={}
        for _,a in ipairs(r.authors) do
            local name=a.name
            if opts.nickname and a.nickname and a.nickname~="" and a.nickname~=name then name=name.." "..a.nickname end
            if name then book.authors[#book.authors+1]=name end
        end
    end
    if #r.genres>0 and custom.keywords==nil then book.genres=r.genres end
    book.series_list={}
    if custom.series~=nil then
        -- Explicit user series override is effective; retain raw series
        -- in the database with visible=0 for provenance.
        if book.series and book.series~="" then book.series_list[1]={name=book.series,path=book.series,number=book.series_index} end
        for _,v in ipairs(r.series) do v.visible=false;book.series_list[#book.series_list+1]=v end
    elseif #r.series>0 then
        book.series_list=r.series
        book.series=r.series[1].path
        if custom.series_index~=nil then
            r.series[1].number=book.series_index
            r.series[1].number_text=book.series_index and tostring(book.series_index) or nil
        else book.series_index=r.series[1].number end
    end
    if #book.series_list==0 and book.series and book.series~="" then
        book.series_list={{name=book.series,path=book.series,number=book.series_index}}
    end
    book.sort_title=book.title:lower()
    return book
end
return M
