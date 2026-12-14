-- Android may terminate the Lua process as soon as ANativeActivity_finish
-- is called. Generic.exit saves settings and tears down hardware *before*
-- that call. Run file transactions there, after the final native flush.
local M={}
function M.schedule(fn)
    local Device=require("device")
    if Device:isAndroid() then
        local Generic=require("device/generic/device")
        local original=assert(Generic.exit)
        Generic.exit=function(d,...)
            Generic.exit=original
            original(d,...)
            local ok,err=pcall(fn)
            if not ok then require("logger").err("ReaderX Android shutdown transaction:",err) end
        end
    else
        local userpatch=require("userpatch")
        local original=userpatch.applyPatches
        userpatch.applyPatches=function(priority)
            original(priority)
            if priority==userpatch.on_exit then
                userpatch.applyPatches=original
                fn()
            end
        end
    end
end
return M
