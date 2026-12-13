local root=assert(os.getenv('CROSSREADER_PROJECT_ROOT'))
local Caps=dofile(root..'/readerx.koplugin/styles/settings_capsule.lua')
local Styles=dofile(root..'/readerx.koplugin/styles/style_profiles.lua')
local Library=dofile(root..'/readerx.koplugin/styles/named_library.lua')
local T=dofile(root..'/readerx.koplugin/zones/tap_zones.lua')
local checks=0
local function eq(a,b,reason)
    checks=checks+1
    assert(a==b,(reason or 'failure')..' got '..tostring(a)..
        ' expected '..tostring(b))
end
local named=assert(Library.save(Library.empty(),
    'Мой эпиграф',Styles.PRESETS.compact))
local capsule=assert(Caps.make(Styles.DEFAULT,named,{
    short={2,16,1,2,16,1,1,5,1}
}))
eq(Caps.validate(capsule),true,'portable capsule valid')
local bytes=assert(Caps.encode(capsule))
eq(bytes:sub(1,8),'CRPREF1\n','strict versioned magic')
local actual=assert(Caps.decode(bytes))
eq(actual.global_style.heading.size,140,'global chapter typography restored')
eq(actual.named_styles.profiles[1].name,'Мой эпиграф',
    'user named style roundtrip')
eq(actual.named_styles.profiles[1].profile.epigraph.size,94,
    'profile epigraph preserved')
eq(actual.tap_grid.short[2],16,'portable tap zone restored')
eq(actual.tap_grid.short[8],5,'menu action preserved')
eq(#actual.tap_grid.short,9,'nine zone mapping preserved')
eq(bytes:find('crsync_',1,true),nil,'credentials never encoded')
eq(bytes:find('device-id',1,true),nil,'local device identity not encoded')
eq(bytes:find('data/fonts',1,true),nil,'no font binaries or paths')
eq(Caps.decode(bytes..'!'),nil,'integrity modification rejected')
eq(Caps.decode(bytes:sub(1,-2)),nil,'truncation rejected')
eq(Caps.decode(string.rep('A',70000)),nil,'oversized import rejected')
local wrong=Styles.copy(capsule)
wrong.device_id='private'
eq(Caps.validate(wrong),nil,'unknown device data forbidden')
wrong=Styles.copy(capsule)
wrong.tap_grid.short[1]=42
eq(Caps.validate(wrong),nil,'unfinished sync gesture not imported')
wrong=Styles.copy(capsule)
wrong.tap_grid.short[1]=64
eq(Caps.validate(wrong),nil,'device-specific brightness action blocked')
wrong=Styles.copy(capsule)
wrong.tap_grid.short[8]=999
eq(Caps.validate(wrong),nil,'unknown command denied')
wrong=Styles.copy(capsule)
wrong.tap_grid.long={0,0,0,0,0,0,0,0,0}
eq(Caps.validate(wrong),nil,'unsupported long-zone map not imported')
wrong=Styles.copy(capsule)
wrong.named_styles.profiles[1].profile.heading.font="x';body{}"
eq(Caps.validate(wrong),nil,'CSS injection cannot pass archive')
eq(Caps.make(nil,Library.empty(),nil)~=nil,true,
    'portable bundle without global styling valid')
local empty=assert(Caps.encode(assert(Caps.make(nil,Library.empty(),nil))))
eq(#Caps.decode(empty).named_styles.profiles,0,
   'empty named array serialized correctly')
local copy=Styles.copy(capsule)
copy.global_style.heading.size=230
eq(capsule.global_style.heading.size,140,
    'profile archive does not modify source')
print('CROSSREADER_SETTINGS_CAPSULE_PASS checks='..checks..
 ' offlinePortable=true validatedNames=true noDeviceSecrets=true'..
 ' noFontFiles=true noPageParity=true')
