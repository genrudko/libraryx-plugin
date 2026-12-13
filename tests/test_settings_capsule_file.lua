local root=assert(os.getenv('CROSSREADER_PROJECT_ROOT'))
local settings=assert(os.getenv('CROSSREADER_PROFILE_TEST_DIR'))
local FS=dofile(root..'/readerx.koplugin/styles/settings_capsule_file.lua')
local Capsule=dofile(root..'/readerx.koplugin/styles/settings_capsule.lua')
local Styles=dofile(root..'/readerx.koplugin/styles/style_profiles.lua')
local Library=dofile(root..'/readerx.koplugin/styles/named_library.lua')
local lfs=require('libs/libkoreader-lfs')
local checks=0
local function eq(a,b,label)
    checks=checks+1
    assert(a==b,(label or 'failure')..': '..tostring(a)..' ~= '..tostring(b))
end
local library=assert(Library.save(Library.empty(),
    'Эпиграф',Styles.PRESETS.compact))
local source=assert(Capsule.make(Styles.DEFAULT,library,
    {short={2,16,1,2,16,1,1,5,1}}))
local first,size=assert(FS.create(settings,source))
eq(size>100,true,'portable archive has real data')
eq(#first,54,'fixed safe filename')
local all=FS.list(settings)
eq(#all,1,'one fresh local archive')
eq(all[1],first,'archive listed')
local dir=settings..'/crossreader-profile-archives'
eq(lfs.symlinkattributes(dir,'permissions'),'rwx------','0700 private folder')
eq(lfs.symlinkattributes(dir..'/'..first,'permissions'),'rw-------','0600 private file')
local after=assert(FS.read(settings,first))
eq(after.named_styles.profiles[1].name,'Эпиграф','Russian named styles stored')
eq(after.global_style.heading.size,140,'global styling intact')
eq(after.tap_grid.short[8],5,'short-grid main menu preserved')
eq(FS.read(settings,'../'..first),nil,'directory traversal forbidden')
local file=io.open(dir..'/'..first,'rb')
local raw=file:read('*a');file:close()
eq(raw:find('crsync_',1,true),nil,'auth token not present')
eq(raw:find('device-id',1,true),nil,'device identifier not present')
local corrupt_name='styles-20261109-153333-'..string.rep('e',24)..'.crpref'
local corrupt=assert(io.open(dir..'/'..corrupt_name,'wb'))
corrupt:write(raw..'x');corrupt:close()
eq(FS.read(settings,corrupt_name),nil,'tampered checksum rejected')
local outside=settings..'/protected'
local f=assert(io.open(outside,'wb'));f:write('keep');f:close()
local symlink='styles-20261109-153334-'..string.rep('f',24)..'.crpref'
assert(os.execute('ln -s '..string.format('%q',outside)..' '..
    string.format('%q',dir..'/'..symlink))==0)
eq(FS.read(settings,symlink),nil,'symlink rejected')
eq(#FS.list(settings),2,'symlink ignored during listing')
local verify=assert(io.open(outside,'rb'))
eq(verify:read('*a'),'keep','symlink target untouched');verify:close()
local second=assert(FS.create(settings,source))
eq(second~=first,true,'cryptographic random archive name prevents overwrite')
eq(#FS.list(settings),3,'multiple snapshots kept, no replacement')
print('CROSSREADER_SETTINGS_CAPSULE_FS_PASS checks='..checks..
    ' privateMode0700_0600=true readonlyIntegrity=true symlinkSafe=true')
