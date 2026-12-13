-- Independently implemented catalog traversal and display grouping.
local C={}
local M=require("libraryxmetadata")
function C.dirname(path)
    local p=tostring(path or ""):match("^(.*)/[^/]+$")
    return p=="" and "/" or p
end
function C.basename(path) return tostring(path or ""):match("([^/]+)$") or tostring(path or "") end
function C.prefix(path,root)
    if type(path)~="string" or type(root)~="string" then return false end
    return path==root or path:sub(1,#root+(root=="/" and 0 or 1))==(root=="/" and "/" or root.."/")
end
function C.folderRows(books,root)
    local dirs,files={},{}
    local prefix=root=="/" and "/" or root.."/"
    for _,book in ipairs(books) do
        if C.prefix(book.path,root) then
            local tail=book.path:sub(#prefix+1)
            local dir=tail:match("^([^/]+)/")
            if dir then dirs[dir]=(dirs[dir] or 0)+1
            elseif tail~="" then files[#files+1]=book end
        end
    end
    return dirs,files
end
function C.buckets(rows,initial)
    local out={}
    for _,row in ipairs(rows) do
        local k=initial(row.sort_name or row.name or row.text or "")
        local bucket=out[k]
        if not bucket then bucket={rows={},count=0};out[k]=bucket end
        bucket.rows[#bucket.rows+1]=row
        bucket.count=bucket.count+(tonumber(row.count) or 1)
    end
    return out
end
function C.authorBooks(books)
    local series={}
    for _,book in ipairs(books) do
        local seen={}
        for _,v in ipairs(M.series(book)) do
            if not seen[v.path] then
                local group=series[v.path] or {}
                series[v.path]=group
                local copy={}
                for k,val in pairs(book) do copy[k]=val end
                copy.series=v.path;copy.series_index=v.number
                group[#group+1]=copy;seen[v.path]=true
            end
        end
    end
    return series
end
return C
