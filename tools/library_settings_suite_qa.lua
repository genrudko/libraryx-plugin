return function(r,base)
 local UI=require("ui/uimanager")
 local f=assert(io.open(base.."/library-suite.log","w"))
 local function log(s) f:write(s.."\n");f:flush() end
 UI:scheduleIn(1,function()
 local ok,err=xpcall(function()
  for i=1,6 do local w=UI:getTopmostVisibleWidget();if not w or w==r.ui then break end;UI:close(w)end
  local lx=assert(r.ui.libraryx)
  local S=require("libraryxsettings")
  local function row(v,id)for _,item in ipairs(v.model.rows)do if item.id==id then return item end end;error("missing "..id)end
  r:openSettings("libraryx")
  local v=r.settings_controller.view
  row(v,"library_settings").action()
  assert(v:frame().route=="library_settings")
  row(v,"library_list").action()
  local initial=S.get("list_show_genres");row(v,"list_show_genres").action();assert(S.get("list_show_genres")~=initial)
  row(v,"list_show_genres").action();assert(S.get("list_show_genres")==initial)
  row(v,"list_density").action();row(v,"choice:5").action();assert(S.get("list_density")==5)
  row(v,"list_density").action();row(v,"choice:auto").action();assert(S.get("list_density")=="auto")
  v:back();row(v,"library_details").action()
  for _,id in ipairs{"details_body_scale","details_title_scale","details_cover_scale","details_show_genres","details_show_metadata","details_show_path"}do assert(row(v,id))end
  v:back();row(v,"library_navigation").action()
  for _,id in ipairs{"show_alphabet","first_letter_threshold","library_page_limit","filter_list","tap_read","hide_duplicates","cyrillic_first","rename_categories"}do assert(row(v,id))end
  row(v,"rename_categories").action();assert(#v.model.rows>0);v:back();v:back()
  row(v,"library_index").action()
  for _,id in ipairs{"scan_on_open","scan_simple","author_nickname","scan_aliases","aliases_path","scan_hidden","scan_nomedia","scan_exclude","scan_now","full_rescan"}do assert(row(v,id))end
  v:back();row(v,"library_language").action();assert(row(v,"language:ru"));v:back()
  assert(row(v,"suite_updates"));assert(row(v,"library_reset"))
  r.settings_controller:forceClose()
  log("PASS complete LibraryX settings in unified ReaderX routes; persisted switches and density")
  assert(require("libraryxsettingsui").show(nil,lx))
  assert(r.settings_controller.view:frame().route=="library_settings")
  r.settings_controller:forceClose()
  log("PASS library standalone settings entry uses shared view")
  local fake={ui={libraryx=lx},path=lx.path,getLibraryRoot=function()return lx:getLibraryRoot()end}
  assert(require("readerxsettings").openLibrary(fake))
  local c=fake.readerx_library_settings;assert(c.library_only and c.view:frame().route=="library_settings")
  row(c.view,"library_list").action();c.view:back();c.view:back();assert(not c.view)
  log("PASS no-book library controller; back returns to host")
 end,debug.traceback)
 if not ok then log("FAIL "..err)end;f:close();UI:quit(ok and 0 or 1)
 end)
end
