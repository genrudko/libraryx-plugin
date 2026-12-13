local root=assert(os.getenv('CROSSREADER_PROJECT_ROOT'))
local folder=assert(os.getenv('CROSSREADER_PROFILE_TEST_DIR'))
local Styles=dofile(root..'/readerx.koplugin/styles/style_profiles.lua')
local Named=dofile(root..'/readerx.koplugin/styles/named_library.lua')
local Capsule=dofile(root..'/readerx.koplugin/styles/settings_capsule.lua')
local FS=dofile(root..'/readerx.koplugin/styles/settings_capsule_file.lua')
local UI=dofile(root..'/readerx.koplugin/styles/portable_ui.lua')
local N=dofile(root..'/readerx.koplugin/styles/named_library_ui.lua')
local dump=require('dump')
local shown={}
local Widget={}
function Widget:new(value)return setmetatable(value,{__index=self})end
package.loaded['ui/uimanager']={
    show=function(_,v)shown[#shown+1]=v end,
    close=function()end,
}
package.loaded['ui/widget/infomessage']=Widget
package.loaded['ui/widget/buttondialog']=Widget
package.loaded['ui/widget/confirmbox']=Widget
package.loaded['datastorage']={getSettingsDir=function()return folder end}
local function settings(path,initial)
    local t={file=path,data=initial or {},fail=false}
    function t:readSetting(k)return self.data[k]end
    function t:saveSetting(k,v)self.data[k]=v end
    function t:delSetting(k)self.data[k]=nil end
    function t:flush()
        if not self.fail then
            local f=assert(io.open(self.file,'wb'))
            f:write('return ',dump(self.data,nil,true))
            f:close()
        end
        return self
    end
    t:flush()
    return t
end
local visual=settings(folder..'/visual.lua')
G_reader_settings=settings(folder..'/global.lua',
    {language='ru',crossreader_zones_enabled=false,
     crossreader_zones_profile={
      short={2,16,1,2,16,1,1,5,1},
      long={0,0,42,0,0,0,0,0,0},header=43,status=64,
     }})
local owner={styles=Styles,store=visual,global_profile=nil,
    draft=Styles.copy(Styles.DEFAULT),
    preview_count=0,
    _update=function(self,profile)
        self.draft=Styles.copy(profile)
        self.preview_count=self.preview_count+1
        return true
    end,
}
owner.named_ui=N
N.init(owner)
local checks=0
local function eq(a,b,label)
    checks=checks+1
    assert(a==b,(label or 'bad')..' got '..tostring(a)..
        ' want '..tostring(b))
end
local mine=Styles.copy(Styles.DEFAULT)
mine.heading.size=190
eq(N.save(owner,'Мой стиль',mine,false),true,'local named profile saved')
eq(#owner.named_profiles.profiles,1,'one named profile persists')
local earlier=assert(UI.export(owner))
eq(#FS.list(folder),1,'settings archive exported')
local first=assert(FS.read(folder,earlier))
eq(first.named_styles.profiles[1].name,'Мой стиль','name safely transferred')
eq(first.tap_grid.short[2],16,'working short actions exported')
eq(first.tap_grid.long,nil,'unsupported long gestures not exported')
eq(first.global_style,nil,'missing global style not invented')
local remote=Styles.copy(Styles.PRESETS.compact)
local extra=Styles.copy(Styles.DEFAULT);extra.heading.size=175
local remote_named=assert(Named.save(Named.empty(),'Мой стиль',remote))
remote_named=assert(Named.save(remote_named,'Чтение без суеты',extra))
local snapshot=assert(Capsule.make(Styles.PRESETS.compact,remote_named,
    {short={1,2,5,16,2,1,5,2,1}}))
local imported=assert(FS.create(folder,snapshot))
local count_before=#FS.list(folder)
UI.review(owner,imported)
local menu=shown[#shown]
eq(#menu.buttons,3,'three independent import scopes')
menu.buttons[1][1].callback()
local conflict=shown[#shown]
eq(type(conflict.cancel_callback),'function',
   'local named style option present')
eq(type(conflict.ok_callback),'function',
   'incoming named style option present')
eq(conflict.text:find('Мой стиль',1,true)~=nil,true,
   'the correct conflict name displayed')
eq(Named.find(owner.named_profiles,'Мой стиль').heading.size,190,
   'before choice current style unchanged')
conflict.ok_callback()
local review=shown[#shown]
eq(type(review.ok_callback),'function','archive changes confirm required')
eq(#FS.list(folder),count_before,'preview did not write backup')
review.ok_callback()
eq(Named.find(owner.named_profiles,'Мой стиль').heading.size,125,
   'imported chosen conflict now saved')
eq(Named.find(owner.named_profiles,'Чтение без суеты').heading.size,175,
   'nonconflicting named style also imported')
eq(#FS.list(folder),count_before+1,
   'original local settings preserved in separate archive')
eq(owner.global_profile,nil,'named import did not set global style')
eq(G_reader_settings:readSetting('crossreader_zones_profile').short[1],2,
   'named import did not change zone controls')
eq(#assert(dofile(visual.file)).named_profiles.profiles,2,
   'named settings physically verified on disk')
UI.review(owner,imported)
shown[#shown].buttons[1][1].callback()
eq(shown[#shown].text:find('Нет именованных',1,true)~=nil,
   true,'repeated identical import idempotent')
-- Imported global style is preview, never committed unless user selects
-- normal "Save as global default" in the existing visual editor.
UI.review(owner,imported)
shown[#shown].buttons[2][1].callback()
eq(owner.preview_count,1,'global style preview invoked')
eq(owner.draft.heading.size,125,'preview uses remote global style')
eq(owner.global_profile,nil,'preview not automatically saved as global')
-- Restoring tap controls changes only the short 3x3 grid; never enables it
-- or replaces the device-specific long/header/status actions.
UI.review(owner,imported)
shown[#shown].buttons[3][1].callback()
local map_conf=shown[#shown]
eq(type(map_conf.ok_callback),'function','zone import requires approval')
eq(G_reader_settings:readSetting('crossreader_zones_profile').short[1],2,
   'no tap-zone mutation before approval')
map_conf.ok_callback()
local actual=assert(dofile(G_reader_settings.file))
eq(actual.crossreader_zones_profile.short[1],1,
   'new 3x3 zone saved and reopened from disk')
eq(actual.crossreader_zones_profile.long[3],42,
   'older long-press mapping deliberately untouched')
eq(actual.crossreader_zones_profile.header,43,
   'device-specific header control retained')
eq(actual.crossreader_zones_enabled,false,
   '3x3 import never enables touch interceptions')
eq(#FS.list(folder),count_before+2,
   'zone import created independent backup')
-- Regression: switching the on-disk CRPREF archive after the confirmation
-- dialog opened must never import the stale cached tap map. Named-profile
-- import already performs a read-back check; tap import needs one too.
UI.review(owner,imported)
shown[#shown].buttons[3][1].callback()
local swapped_archive_prompt=shown[#shown]
local file_path=folder..'/crossreader-profile-archives/'..imported
local original_file=assert(io.open(file_path,'rb'))
local original_bytes=assert(original_file:read('*a'));original_file:close()
local swapped_grid=assert(Capsule.make(Styles.PRESETS.compact,remote_named,
    {short={2,2,5,16,2,1,5,2,1}}))
local changed=assert(io.open(file_path,'wb'))
changed:write(assert(Capsule.encode(swapped_grid)))
changed:close()
swapped_archive_prompt.ok_callback()
eq(#FS.list(folder),count_before+2,
   'replaced source archive must not create a backup or restore')
eq(shown[#shown].text:find('Архив изменился',1,true)~=nil,true,
   'changed CRPREF source is rejected visibly')
local restored=assert(io.open(file_path,'wb'))
restored:write(original_bytes);restored:close()
-- Regression: while the restore prompt is open, a second process can
-- change the same global LuaSettings file. A stale import must NOT flush
-- its cached settings object and erase the other process's changes.
UI.review(owner,imported)
shown[#shown].buttons[3][1].callback()
local stale_zones_prompt=shown[#shown]
local fresh_on_disk=assert(dofile(G_reader_settings.file))
fresh_on_disk.external_marker='saved-from-another-session'
local fresh_file=assert(io.open(G_reader_settings.file,'wb'))
fresh_file:write('return ',dump(fresh_on_disk,nil,true))
fresh_file:close()
stale_zones_prompt.ok_callback()
eq(assert(dofile(G_reader_settings.file)).external_marker,
   'saved-from-another-session',
   'stale tap-grid import cannot destroy a newer unrelated preference')
eq(G_reader_settings.data.external_marker,nil,
   'stale zones import must not fabricate in-memory external data')
-- A damaged settings path is not a reason to pretend success or erase
-- any original profile library.
visual.fail=true
local newstyle=Styles.copy(Styles.DEFAULT)
newstyle.heading.size=205
eq(N.save(owner,'Плохой диск',newstyle,false),nil,
   'fake-success LuaSettings flush does not create named preset')
eq(#owner.named_profiles.profiles,2,
   'failed persistent write leaves local named set intact')
eq(#assert(dofile(visual.file)).named_profiles.profiles,2,
   'failed persistent write leaves disk named set intact')
visual.fail=false
print('CROSSREADER_PORTABLE_STYLES_GUI_PASS checks='..checks..
    ' namedConflictExplicit=true backupBeforeReplace=true'..
    ' globalPreviewOnly=true shortTapGridVerified=true noDeviceSecrets=true')
