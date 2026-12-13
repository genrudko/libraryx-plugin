local function slurp(path)
    local f=assert(io.open(path,'r')); local s=f:read('*a'); f:close(); return s
end
local ui=slurp('libraryui.lua')
local settings=slurp('libraryxsettingsui.lua')
assert(ui:find('local SettingsUI = require("libraryxsettingsui")',1,true), 'LibraryUI does not import settings UI')
assert(ui:find('text=L("settings")',1,true), 'settings row missing from Library root')
assert(ui:find('SettingsUI.show(self.plugin.ui and self.plugin.ui.menu,self.plugin)',1,true), 'root settings callback missing')
assert(settings:find('function SettingsUI.show(filemanager_menu, plugin)',1,true), 'standalone settings screen missing')
assert(settings:find('Choice.show(title,nil,{factory=rows,host=filemanager_menu})',1,true))
assert(not settings:find('TouchMenu:new{',1,true))
assert(settings:find('local root = SettingsUI.menu()',1,true), 'standalone settings does not reuse settings definitions')
assert(settings:find('return root.sub_item_table or {}',1,true))
print('test_root_settings_static: PASS')
