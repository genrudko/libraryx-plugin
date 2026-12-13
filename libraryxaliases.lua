local A={}
local function trim(s) return (s:gsub("^%s+",""):gsub("%s+$","")) end
function A.key(s,lower)
    s=tostring(s or ""):gsub("Ё","Е"):gsub("ё","е"):gsub(" "," "):gsub("[.,=]"," "):gsub("%s+"," ")
    return (lower or string.lower)(trim(s))
end
function A.parse(s,lower)
    local map={}
    for line in (s:gsub("^\239\187\191","").."\n"):gmatch("([^\n]*)\n") do
        local left,right=line:match("^([^=]+)=([^=]+)$")
        if left and right then
            local k=A.key(left,lower)
            right=trim(right:gsub(",","." ):gsub(" "," "):gsub("%s+"," "))
            if k~="" and right~="" then map[k]=right end
        end
    end
    return map
end
function A.apply(names,map,lower)
    if not map then return names end
    local out,seen={},{}
    for _,name in ipairs(names or {}) do
        local k=A.key(name,lower)
        local canonical=map[k] or name
        map[k]=canonical
        if not seen[canonical] then seen[canonical]=true;out[#out+1]=canonical end
    end
    return out
end
return A
