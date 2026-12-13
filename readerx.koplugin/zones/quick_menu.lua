-- CrossReader floating command palette: portable, editable and independent of
-- KOReader's action handlers. Each row can contain 1, 2 or 3 buttons.
local M = {}
M.MAX_ROWS=8
M.MAX_COLUMNS=3
local allowed={
    next_page=true,previous_page=true,main_menu=true,
    table_of_contents=true,bookmarks=true,reading_settings=true,
    book_status=true,visual_styles=true,library=true,
    previous_chapter=true,next_chapter=true,history_back=true,
    history_forward=true,bookmark_toggle=true,
    bookmark_previous=true,bookmark_next=true,
    text_search=true,go_to_page=true,energy_sync_progress=true,
    sync_settings=true,backup_settings=true,
}
M.ALLOWED=allowed

M.DEFAULT={
    version=1,
    mode='labels',
    rows={
        {'previous_page','table_of_contents','next_page'},
        {'bookmarks','library','reading_settings'},
        {'book_status','visual_styles','main_menu'},
        {'previous_chapter','next_chapter'},
        {'history_back','bookmark_toggle','history_forward'},
        {'text_search','go_to_page'},
        {'sync_settings','backup_settings'},
    },
}
local function copy(value)
    local result={version=1,mode=value.mode or 'labels',rows={}}
    for _,row in ipairs(value.rows) do
        local r={}
        for _,action in ipairs(row) do r[#r+1]=action end
        result.rows[#result.rows+1]=r
    end
    return result
end
function M.default() return copy(M.DEFAULT) end
function M.allowed(action) return allowed[action]==true end

-- Defensive loading: older settings, corrupted buttons and unsupported
-- commands must never dispatch arbitrary KOReader/network actions.
function M.normalize(value)
    if type(value)~='table' or value.version~=1 or
       type(value.rows)~='table' then return M.default() end
    local result={version=1,mode=value.mode=='symbols' and 'symbols' or 'labels',rows={}}
    for i=1,math.min(M.MAX_ROWS,#value.rows) do
        local source=value.rows[i]
        if type(source)=='table' then
            local row={}
            for j=1,math.min(M.MAX_COLUMNS,#source) do
                if M.allowed(source[j]) then row[#row+1]=source[j] end
            end
            if #row>0 then result.rows[#result.rows+1]=row end
        end
    end
    return #result.rows>0 and result or M.default()
end
local function valid_slot(model,r,c)
    return type(r)=='number' and type(c)=='number'
       and r%1==0 and c%1==0
       and model.rows[r]~=nil and model.rows[r][c]~=nil
end
function M.replace(model,r,c,action)
    if not M.allowed(action) or not valid_slot(model,r,c) then return nil end
    local result=copy(model)
    result.rows[r][c]=action
    return result
end
function M.remove(model,r,c)
    if not valid_slot(model,r,c) then return nil end
    if #model.rows==1 and #model.rows[1]==1 then return nil end
    local result=copy(model)
    table.remove(result.rows[r],c)
    if #result.rows[r]==0 then table.remove(result.rows,r) end
    return result
end
function M.insert_after(model,r,c,action)
    if not M.allowed(action) or not valid_slot(model,r,c) or
       #model.rows[r]>=M.MAX_COLUMNS then return nil end
    local result=copy(model)
    table.insert(result.rows[r],c+1,action)
    return result
end
function M.append_row(model,action)
    if not M.allowed(action) or #model.rows>=M.MAX_ROWS then return nil end
    local result=copy(model)
    result.rows[#result.rows+1]={action}
    return result
end
function M.move(model,r,c,offset)
    if not valid_slot(model,r,c) or (offset~=-1 and offset~=1) then return nil end
    local slots={}
    for ri,row in ipairs(model.rows) do
        for ci=1,#row do slots[#slots+1]={ri,ci} end
    end
    local found
    for i,slot in ipairs(slots) do
        if slot[1]==r and slot[2]==c then found=i;break end
    end
    local other=found and slots[found+offset]
    if not other then return nil end
    local result=copy(model)
    result.rows[r][c],result.rows[other[1]][other[2]]=
        result.rows[other[1]][other[2]],result.rows[r][c]
    return result
end
function M.set_mode(model,mode)
    if mode~='symbols' and mode~='labels' then return nil end
    local result=copy(model)
    result.mode=mode
    return result
end

function M.count(model)
    local total=0
    for _,row in ipairs(model.rows) do total=total+#row end
    return total
end
return M
