-- Session-independent catalog criteria. One language, format, date and
-- reading state; explicit include/exclude genre sets. AND between categories.
local F={}
local M=require("libraryxmetadata")
local Groups=require("libraryxgenres")
local age_days={last_7_days=7,last_14_days=14,last_31_days=31,last_92_days=92,last_183_days=183,last_365_days=365,today=1,last_30_days=30,older=-1}
F.age_order={"last_7_days","last_14_days","last_31_days","last_92_days","last_183_days","last_365_days"}
F.genre_order=Groups.order
local Aliases=require("libraryxaliases")
function F.language(b)
    local s=tostring(type(b)=="table" and (b.language or "") or b or ""):upper():gsub("^%s+",""):gsub("%s+$","")
    local map={RUS="RU",RUSSIAN="RU",BUL="BG",CHINESE="ZH",EPO="EO",UK="UA",UKR="UA",UND="*",ENG="EN",DEU="DE",FRA="FR"}
    return map[s] or (#s<2 and "*" or s:sub(1,2))
end
local allowed={language=true,format=true,scan_date=true,novelty=true,text=true,status=true}
function F.normalize(raw)
    local out={}
    if type(raw)~="table" then return out end
    for k in pairs(allowed) do
        if type(raw[k])=="string" and raw[k]~="" then out[k]=raw[k] end
    end
    local status={with_series=true,without_series=true,started_books=true,unopened_books=true}
    local novelty=age_days
    if out.status and not status[out.status] then out.status=nil end
    if out.novelty and not novelty[out.novelty] then out.novelty=nil end
    if out.language then out.language=F.language(out.language) end
    if out.format then out.format=out.format:upper() end
    if type(raw.genres)=="table" then
        local genres={}
        for k,v in pairs(raw.genres) do
            if type(k)=="string" and k~="" and (v==1 or v==-1) then genres[k]=v end
        end
        if next(genres) then out.genres=genres end
    end
    return out
end
function F.active(state) return next(state or {})~=nil end
function F.genres(b)
    local out={}
    for g in tostring(b.genres or ""):gmatch("[^\n]+") do
        if not g:match("^%s*%d+%s*$") then
        out[g]=true
        local groups=Groups.tags[g:lower():gsub("^%s+",""):gsub("%s+$","")]
        if groups then for _,group in ipairs(groups) do out[group]=true end
        else out["group:other"]=true end
        end
    end
    return out
end
function F.format(b)
    if tostring(b.path or ""):lower():match("%.fb2%.zip$") then return "FB2.ZIP" end
    return tostring(b.format or ""):upper()
end
function F.noveltyMatches(b,key,now)
    local n=age_days[key]
    if not n then return false end
    local day=os.date("*t",now);day.hour=0;day.min=0;day.sec=0
    local midnight=os.time(day)
    local dt=tonumber(b.filemtime) or 0
    if n<0 then return dt<=midnight-30*86400 end
    return dt>midnight-n*86400
end
function F.scanDate(b)
    local ts=tonumber(b.scanned_at or b.added_at)
    return ts and os.date("%Y-%m-%d %H:%M:%S",ts) or ""
end
function F.matches(b,state,skip,now,lower)
    lower=lower or string.lower
    now=now or os.time()
    if skip~="language" and state.language and F.language(b)~=state.language then return false end
    if skip~="format" and state.format and F.format(b)~=state.format then return false end
    if skip~="scan_date" and state.scan_date and F.scanDate(b)~=state.scan_date and F.scanDate(b):sub(1,10)~=state.scan_date then return false end
    if skip~="novelty" and state.novelty and not F.noveltyMatches(b,state.novelty,now) then return false end
    if skip~="genres" and state.genres then
        local tags=F.genres(b)
        for tag,wanted in pairs(state.genres) do
            if wanted==1 and not tags[tag] or wanted==-1 and tags[tag] then return false end
        end
    end
    if skip~="status" and state.status then
        local progress=tonumber(b.percent_finished) or 0
        local series=b.series and b.series~=""
        if state.status=="with_series" and not series
            or state.status=="without_series" and series
            or state.status=="started_books" and not (progress>0 and progress<1)
            or state.status=="unopened_books" and b.last_read_at then return false end
    end
    if skip~="text" and state.text then
        local hay=lower(table.concat({b.genres or "",b.date or "",b.publication_year or "",b.year or ""},"\n"))
        if not hay:find(lower(state.text),1,true) then return false end
    end
    return true
end
function F.apply(books,state,skip,now,lower)
    state=state or {}
    if not F.active(state) then return books end
    local out={}
    now=now or os.time()
    for _,b in ipairs(books) do
        if F.matches(b,state,skip,now,lower) then out[#out+1]=b end
    end
    return out
end
function F.counts(books,field,now)
    local out={}
    now=now or os.time()
    local function bump(v)
        if v and v~="" then out[v]=(out[v] or 0)+1 end
    end
    for _,b in ipairs(books) do
        if field=="genres" then for tag in pairs(F.genres(b)) do bump(tag) end
        elseif field=="language" then bump(F.language(b))
        elseif field=="format" then bump(F.format(b))
        elseif field=="scan_date" then bump(F.scanDate(b))
        elseif field=="novelty" then
            for _,key in ipairs(F.age_order) do if F.noveltyMatches(b,key,now) then bump(key) end end
        elseif field=="status" then
            if b.series and b.series~="" then bump("with_series") else bump("without_series") end
            if not b.last_read_at then bump("unopened_books") end
            local progress=tonumber(b.percent_finished) or 0
            if progress>0 and progress<1 then bump("started_books") end
        end
    end
    return out
end
function F.hideDuplicates(books,lower)
    lower=lower or string.lower
    local maxima={}
    local function keys(b)
        local result={}
        if b.title and b.title~="" and b.authors and b.authors~="" then
            for author in b.authors:gmatch("[^\n]+") do result[#result+1]=Aliases.key(author,lower).."\0"..lower(b.title) end
        end
        return result
    end
    for _,b in ipairs(books) do
        for _,k in ipairs(keys(b)) do maxima[k]=math.max(maxima[k] or 0,tonumber(b.filemtime) or 0) end
    end
    local out={}
    for _,b in ipairs(books) do
        local old=false
        for _,k in ipairs(keys(b)) do if (tonumber(b.filemtime) or 0)<maxima[k] then old=true;break end end
        if not old then out[#out+1]=b end
    end
    return out
end
function F.summary(books)
    local r={books=#books,authors={},series={},titles={},folders={},unknown_authors=0}
    local function bump(t,k) if k and k~="" then t[k]=(t[k] or 0)+1 end end
    for _,b in ipairs(books) do
        local seen={}
        if not b.authors or b.authors=="" then r.unknown_authors=r.unknown_authors+1 end
        for name in tostring(b.authors or ""):gmatch("[^\n]+") do
            if not seen[name] then bump(r.authors,name);seen[name]=true end
        end
        local seen_series={}
        for _,v in ipairs(M.series(b)) do if not seen_series[v.path] then bump(r.series,v.path);seen_series[v.path]=true end end
        bump(r.titles,b.title)
        bump(r.folders,tostring(b.path or ""):match("^(.*)/[^/]+$"))
    end
    return r
end
function F.countKeys(t)
    local n=0
    for _ in pairs(t or {}) do n=n+1 end
    return n
end
return F
