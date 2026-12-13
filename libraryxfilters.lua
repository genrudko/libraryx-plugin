-- Session-independent catalog criteria. One language, format, date and
-- reading state; explicit include/exclude genre sets. AND between categories.
local F={}
local allowed={language=true,format=true,scan_date=true,novelty=true,text=true,status=true}
function F.normalize(raw)
    local out={}
    if type(raw)~="table" then return out end
    for k in pairs(allowed) do
        if type(raw[k])=="string" and raw[k]~="" then out[k]=raw[k] end
    end
    local status={with_series=true,without_series=true,started_books=true,unopened_books=true}
    local novelty={today=true,last_7_days=true,last_30_days=true,older=true}
    if out.status and not status[out.status] then out.status=nil end
    if out.novelty and not novelty[out.novelty] then out.novelty=nil end
    if out.language then out.language=out.language:upper() end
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
    for g in tostring(b.genres or ""):gmatch("[^\n]+") do out[g]=true end
    return out
end
function F.format(b)
    if tostring(b.path or ""):lower():match("%.fb2%.zip$") then return "FB2.ZIP" end
    return tostring(b.format or ""):upper()
end
function F.novelty(b,now)
    local age=math.max(0,now-(tonumber(b.filemtime) or 0))
    if age<86400 then return "today" end
    if age<7*86400 then return "last_7_days" end
    if age<30*86400 then return "last_30_days" end
    return "older"
end
function F.scanDate(b)
    local ts=tonumber(b.added_at)
    return ts and os.date("%Y-%m-%d",ts) or ""
end
function F.matches(b,state,skip,now,lower)
    lower=lower or string.lower
    now=now or os.time()
    if skip~="language" and state.language and tostring(b.language or ""):upper()~=state.language then return false end
    if skip~="format" and state.format and F.format(b)~=state.format then return false end
    if skip~="scan_date" and state.scan_date and F.scanDate(b)~=state.scan_date then return false end
    if skip~="novelty" and state.novelty and F.novelty(b,now)~=state.novelty then return false end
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
        local hay=lower(table.concat({b.title or "",b.authors or "",b.series or "",b.genres or "",b.path or ""},"\n"))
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
        elseif field=="language" then bump(tostring(b.language or ""):upper())
        elseif field=="format" then bump(F.format(b))
        elseif field=="scan_date" then bump(F.scanDate(b))
        elseif field=="novelty" then bump(F.novelty(b,now))
        elseif field=="status" then
            if b.series and b.series~="" then bump("with_series") else bump("without_series") end
            if not b.last_read_at then bump("unopened_books") end
            local progress=tonumber(b.percent_finished) or 0
            if progress>0 and progress<1 then bump("started_books") end
        end
    end
    return out
end
function F.summary(books)
    local r={books=#books,authors={},series={},titles={},folders={}}
    local function bump(t,k) if k and k~="" then t[k]=(t[k] or 0)+1 end end
    for _,b in ipairs(books) do
        local seen={}
        for name in tostring(b.authors or ""):gmatch("[^\n]+") do
            if not seen[name] then bump(r.authors,name);seen[name]=true end
        end
        bump(r.series,b.series);bump(r.titles,b.title)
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
