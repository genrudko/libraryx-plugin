-- Durable state contains identifiers and queries, never callbacks or book rows.
local N={}
local routes={root=true,books=true,authors=true,author=true,author_series=true,series=true,
    series_books=true,titles=true,folders=true,folder=true,recent=true,random=true,
    favorites=true,goto_book=true,goto_author=true,goto_series=true,goto_folder=true,filters=true,filter_values=true}
function N.normalize(value)
    local out={version=1,frames={}}
    if type(value)~="table" or value.version~=1 or type(value.frames)~="table" then return out end
    for i,frame in ipairs(value.frames) do
        if i>14 or type(frame)~="table" or type(frame.route)~="table" then break end
        local route=frame.route
        if not routes[route.kind] or i==1 and route.kind~="root" or i>1 and route.kind=="root" then break end
        local r={kind=route.kind}
        for _,k in ipairs{"id","name","letter","path","slug","field","label","series","parent_id","block"} do
            local v=route[k]
            if type(v)=="string" and #v<=4096 or type(v)=="number" and v==v then r[k]=v end
        end
        local query=type(frame.query)=="string" and frame.query:sub(1,4096) or ""
        local page=tonumber(frame.page) or 1
        if page~=page then page=1 end
        local position=tonumber(frame.position) or 1
        if position~=position then position=1 end
        out.frames[#out.frames+1]={route=r,query=query,page=math.max(1,math.min(10000000,math.floor(page))),position=math.max(1,math.min(10000000,math.floor(position)))}
    end
    return out
end
return N
