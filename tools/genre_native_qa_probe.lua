return function(ui,base)
 local UI=require("ui/uimanager");local M=require("libraryxmetadata")
 UI:scheduleIn(.3,function()
  local f=assert(io.open(base.."/genre-native.log","w"))
  for _,n in ipairs{"no_genre","blank_genre","keyword","keyword_date","date_attr","date_text","date_both","source_genre","unknown_genre","no_genre_no_series"} do
    local path=base.."/genre-lab/"..n..".fb2.zip"
    local native=ui.plugin.ui.bookinfo:getDocProps(path)
    local r=assert(M.read(path))
    f:write(n," native.keywords=",string.format("%q",tostring(native.keywords))," rich.date=",tostring(r.date)," rich.genres=",table.concat(r.genres,";")," native.series=",tostring(native.series),"\n")
  end
  f:close();UI:quit(0)
 end)
end
