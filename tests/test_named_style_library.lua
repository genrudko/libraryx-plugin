local root=assert(os.getenv('CROSSREADER_PROJECT_ROOT'))
local Styles=dofile(root..'/readerx.koplugin/styles/style_profiles.lua')
local Lib=dofile(root..'/readerx.koplugin/styles/named_library.lua')
local checks=0
local function eq(a,b,what)
    checks=checks+1
    assert(a==b,(what or 'assertion')..': '..tostring(a)..' vs '..tostring(b))
end
local empty=assert(Lib.load(nil))
eq(#empty.profiles,0,'no forced presets')
eq(Lib.validate(empty),true,'empty collection valid')
local first=Styles.copy(Styles.DEFAULT)
first.heading.size=190
local lib=assert(Lib.save(empty,'Заголовки как в AlReaderX',first,false))
eq(#lib.profiles,1,'named style created')
eq(#empty.profiles,0,'original collection never modified')
eq(Lib.find(lib,'Заголовки как в AlReaderX').heading.size,190,
    'Unicode name and exact style preserved')
eq(Lib.save(lib,'Заголовки как в AlReaderX',Styles.DEFAULT),nil,
    'duplicate cannot silently overwrite')
local next=Styles.copy(first)
next.heading.size=200
local renamed=assert(Lib.save(lib,'Заголовки как в AlReaderX',next,true))
eq(Lib.find(renamed,'Заголовки как в AlReaderX').heading.size,200,
    'explicit overwrite changes value')
eq(Lib.find(lib,'Заголовки как в AlReaderX').heading.size,190,
    'previous saved state remains available')
local merged=assert(Lib.save(renamed,'Ночной',Styles.PRESETS.compact))
local names=assert(Lib.names(merged))
eq(#names,2,'two presets enumerated')
eq(names[1],'Заголовки как в AlReaderX','names sorted deterministically')
eq(merged.profiles[1].profile.heading.size,200,'saved sections intact')
local deleted=assert(Lib.remove(merged,'Ночной'))
eq(#deleted.profiles,1,'explicit delete removes just selected')
eq(#merged.profiles,2,'previous library snapshot left intact')
eq(Lib.remove(merged,'Unknown'),nil,'unknown entry refused')
for _,bad in ipairs({'','\0bad',' /temp','name/one','name\\two',
    string.rep('x',122),'  Spaces','Trailing ','Bad\nName',
    'has<markup>'}) do
    eq(Lib.save(empty,bad,Styles.DEFAULT),nil,'unsafe name denied')
end
eq(Lib.valid_name(string.char(0xc0,0xaf)),false,'overlong UTF-8 rejected')
eq(Lib.valid_name(string.char(0xed,0xa0,0x80)),false,
    'surrogate UTF-8 rejected')
eq(Lib.valid_name(string.char(0xf4,0x90,0x80,0x80)),false,
    'beyond Unicode maximum rejected')
eq(Lib.valid_name(string.char(0xe2,0x82)),false,
    'truncated Unicode rejected')
local bad_profile=Styles.copy(first)
bad_profile.heading.font="p';body{display:none}"
eq(Lib.save(empty,'Unsafe',bad_profile),nil,'CSS injection rejected')
local malformed={schema=1,profiles={{name='same',profile=Styles.DEFAULT},
    {name='same',profile=Styles.DEFAULT}}}
eq(Lib.load(malformed),nil,'duplicate library rejected')
malformed={schema=1,profiles={[2]={name='missing',profile=Styles.DEFAULT}}}
eq(Lib.load(malformed),nil,'sparse library rejected')
malformed={schema=1,profiles={},privateKey='no'}
eq(Lib.load(malformed),nil,'unknown sensitive field rejected')
local trial=empty
for n=1,32 do trial=assert(Lib.save(trial,'Profile '..n,Styles.DEFAULT)) end
eq(#trial.profiles,32,'maximum profiles supported')
eq(Lib.save(trial,'Overflow',Styles.DEFAULT),nil,'overflow denied')
eq(Lib.save(trial,'Profile 1',first,true)~=nil,true,
   'explicit overwrite still permitted at capacity')
local external=assert(Lib.find(merged,'Ночной'))
external.heading.size=200
eq(Lib.find(merged,'Ночной').heading.size,125,
   'reader cannot modify saved library by reference')
local remote=assert(Lib.save(Lib.empty(),
    'Заголовки как в AlReaderX',Styles.PRESETS.compact))
remote=assert(Lib.save(remote,'Новый стиль',Styles.DEFAULT))
local before=Lib.merge(merged,remote)
eq(before.unresolved,1,'collision requires user')
eq(before.added,1,'nonconflicting new name staged')
eq(Lib.find(merged,'Заголовки как в AlReaderX').heading.size,
    200,'original unaffected before choosing')
local kept=Lib.merge(merged,remote,
    {['Заголовки как в AlReaderX']='keep'})
eq(kept.unresolved,0,'explicit keep resolves style collision')
eq(kept.kept,1,'local style retained')
eq(Lib.find(kept.updated,'Заголовки как в AlReaderX').heading.size,
    200,'local profile retained in staged merge')
local imported=Lib.merge(merged,remote,
    {['Заголовки как в AlReaderX']='incoming'})
eq(imported.overwritten,1,'explicit incoming profile replaces')
eq(Lib.find(imported.updated,'Заголовки как в AlReaderX').heading.size,
    125,'new profile has remote values')
eq(Lib.find(imported.updated,'Новый стиль').heading.size,140,
    'new name merged independently')
eq(Lib.merge(merged,remote,{['Заголовки как в AlReaderX']='latest'}),
    nil,'timestamp/last-write-wins not accepted')
eq(Lib.merge(merged,remote,{['Unknown']='incoming'}),
    nil,'orphaned choice rejected')
print('CROSSREADER_NAMED_STYLE_LIBRARY_PASS checks='..checks..
      ' unicodeNames=true explicitOverwrite=true safeCss=true immutable=true')
