local root=assert(os.getenv('CROSSREADER_PROJECT_ROOT'))
local folder=assert(os.getenv('CROSSREADER_PROFILE_TEST_DIR'))
local expect_fat=os.getenv('READERX_TEST_FAT')=='1'
local FS=dofile(root..'/readerx.koplugin/styles/settings_capsule_file.lua')
local Capsule=dofile(root..'/readerx.koplugin/styles/settings_capsule.lua')
local Styles=dofile(root..'/readerx.koplugin/styles/style_profiles.lua')
local Named=dofile(root..'/readerx.koplugin/styles/named_library.lua')
local UI=dofile(root..'/readerx.koplugin/styles/portable_ui.lua')
local lfs=require('libs/libkoreader-lfs')
local logger=require('logger')
local name='Стиль Kindle'
local library=assert(Named.save(Named.empty(),name,Styles.PRESETS.compact))
local source=assert(Capsule.make(Styles.DEFAULT,library,{short={2,16,1,2,16,1,1,5,1}}))
local original=assert(lfs.currentdir())
assert(lfs.chdir(folder));assert(lfs.mkdir('settings'))
local path='./settings'
local archive,size,fat=FS.create(path,source)
assert(archive,size);assert(fat==expect_fat)
local dir,detected=FS.folder(path)
assert(dir==folder..'/settings/crossreader-profile-archives' and detected==expect_fat)
assert(FS.read(path,archive).named_styles.profiles[1].name==name)
assert(FS.read(folder..'/settings',archive).global_style.heading.size==140)
assert(FS.list(path)[1]==archive)
local second=assert(FS.create(path,source));assert(second~=archive and #FS.list(path)==2)
assert(not pcall(FS.folder,'./settings/../settings'))
local file=assert(io.open(dir..'/'..second,'ab'));file:write('x');file:close()
assert(not FS.read(path,second));assert(FS.read(path,archive))
assert(not FS.read(path,'../'..archive))
if not expect_fat then
 assert(lfs.symlinkattributes(dir,'permissions')=='rwx------')
 assert(lfs.symlinkattributes(dir..'/'..archive,'permissions')=='rw-------')
end
-- Exercise the exact export UI path with DataStorage returning ./settings.
local shown={}
package.loaded['datastorage']={getSettingsDir=function() return path end}
package.loaded['ui/uimanager']={show=function(_,v) shown[#shown+1]=v end}
package.loaded['ui/widget/infomessage']={new=function(_,v)return v end}
G_reader_settings={readSetting=function(_,k) if k=='language' then return 'ru' end end}
local from_ui=assert(UI.export({global_profile=Styles.DEFAULT,named_profiles=library}))
assert(FS.read(path,from_ui))
assert(shown[#shown].text:find(dir,1,true))
assert(shown[#shown].text:find(expect_fat and 'Накопитель FAT' or 'Не зашифрован',1,true))
assert(#FS.list(path)==3)
-- Failures must show a reason, not pretend that an archive exists.
package.loaded['datastorage'].getSettingsDir=function() return './missing' end
assert(not UI.export({global_profile=Styles.DEFAULT,named_profiles=library}))
assert(shown[#shown].text:find('invalid settings directory',1,true))
assert(lfs.chdir(original))
print('PASS relative settings, absolute readback, export UI, unique names, checksum, traversal, diagnostic, FAT='..tostring(expect_fat))
