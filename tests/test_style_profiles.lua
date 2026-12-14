local root=assert(os.getenv('CROSSREADER_PROJECT_ROOT') or '.')
local S=dofile(root..'/readerx.koplugin/styles/style_profiles.lua')
local checks=0
local function eq(a,b,name)
    checks=checks+1
    assert(a==b,(name or '')..' got='..tostring(a)..' expected='..tostring(b))
end
eq(S.validate(S.DEFAULT),true,'default valid')
eq(S.validate(S.PRESETS.compact),true,'compact valid')
local p=S.copy(S.DEFAULT)
p.heading.size=175
eq(S.DEFAULT.heading.size,140,'deep copy')
eq(S.set(p,'heading','size',175)~=nil,true,'valid setter')
eq(S.set(p,'heading','size',241),nil,'reject invalid size')
eq(S.set(p,'epigraph','left',-2),nil,'reject negative margins')
eq(S.set(p,'heading','font',"Bad';body {display:none}"),nil,'reject CSS injection')
eq(S.set(p,'heading','font','Philosopher')~=nil,true,'allow named font')
eq(S.set(p,'unknown','font','Noto'),nil,'unknown section rejected')
local invalid=S.copy(p);invalid.secret='s'
eq(S.validate(invalid),false,'extra keys rejected')
local fb=assert(S.css(S.DEFAULT,'fb2'))
local eb=assert(S.css(S.DEFAULT,'epub'))
eq(fb:find('section > epigraph',1,true)~=nil,true,'FB2 epigraph')
eq(fb:find('section > epigraph text-author',1,true)~=nil,true,'FB2 epigraph signature')
eq(fb:find('section > title',1,true)~=nil,true,'FB2 chapter heading')
eq(fb:find('section > title p',1,true)~=nil,true,'FB2 centered heading paragraph')
eq(fb:find('page-break-before',1,true),nil,'do not enforce page breaks/AlReader parity')
eq(fb:find('letter-spacing',1,true),nil,'no word/letter spacing calibration')
eq(fb:find('body:not([name="notes"]):not([name="comments"])',1,true)~=nil,
   true,'FB2 selectors exclude secondary note bodies')
eq(eb:find('h1 {',1,true)~=nil,true,'EPUB heading')
eq(eb:find('.epigraph, [type~="epigraph"], [role~="doc-epigraph"] {',1,true)~=nil,
   true,'EPUB exact style matches explicit CSS and EPUB3 structural semantics')
eq(eb:find('[type~="epigraph"] p',1,true)~=nil,true,
   'EPUB3 epigraph paragraph text scoped properly')
eq(eb:find('[role~="doc-epigraph"] .author',1,true)~=nil,true,
   'EPUB3 ARIA role epigraph attribution')
eq(eb:find('.epigraph-text',1,true),nil,
   'EPUB exact does not infer publisher-specific class')
eq(eb:find('blockquote {',1,true),nil,'non-epigraph blockquote not restyled')
eq(eb:find('body p',1,true)~=nil,true,'EPUB paragraph')
eq(S.css(S.DEFAULT,'pdf'),nil,'unhandled format rejected')
local e=S.copy(S.DEFAULT)
e.heading.font='Philosopher'
local css=assert(S.css(e,'fb2'))
eq(css:find("font-family: 'Philosopher';",1,true)~=nil,true,'title font output')
eq(css:find('font-family: ',1,true)~=nil,true,'supported CSS typography property')
local broken=S.copy(e);broken.author.font='foo\\bar'
eq(S.css(broken,'fb2'),nil,'cannot inject CSS via font')
broken=S.copy(e);broken.heading.before=0/0
eq(S.css(broken,'fb2'),nil,'NaN rejected')
broken=S.copy(e);broken.paragraph.align='hide'
eq(S.css(broken,'fb2'),nil,'unexpected enum rejected')
local exact=S.copy(S.DEFAULT)
eq(S.epubMode(exact),'exact','v1 profile uses conservative EPUB mode')
eq(S.setEpubMode(exact,'unsupported'),nil,'reject unsupported mode')
eq(S.setEpubMode(exact,'all_quotes'),nil,'do not accept arbitrary selector mode')
local common=assert(S.setEpubMode(exact,'common'))
eq(common.epub_epigraph_mode,'common','selected mode stored')
eq(S.epubMode(exact),'exact','setEpubMode does not mutate original')
local common_css=assert(S.css(common,'epub'))
eq(common_css:find('.epigraph1',1,true)~=nil,true,'common EPUB epigraph class')
eq(common_css:find('.epigraph-text',1,true)~=nil,true,'common epigraph hyphen class')
eq(common_css:find('.epigraph_text',1,true)~=nil,true,'common epigraph underscore class')
eq(common_css:find('blockquote {',1,true),nil,'common mode does not style generic quote')
local allquotes=assert(S.setEpubMode(common,'blockquotes'))
local quote_css=assert(S.css(allquotes,'epub'))
eq(quote_css:find('.epigraph-block, blockquote {',1,true)~=nil,true,
   'opt-in all quotes extends all common variants')
eq(quote_css:find('.epigraph-text',1,true)~=nil,true,
   'opt-in all quotes retains common epigraphs')
eq(S.css(allquotes,'fb2'),S.css(common,'fb2'),
   'EPUB-specific matching must not change FB2 CSS')
local invalid_mode=S.copy(exact)
invalid_mode.epub_epigraph_mode='blockquote;body{display:none}'
eq(S.validate(invalid_mode),false,'malicious selector rejected')
eq(S.css(invalid_mode,'epub'),nil,'malicious selector never reaches CSS')
-- Chapter-start policy extends existing v1 profiles without migrating or
-- modifying the page-breaking behavior of historical saved styles.
local chapter=S.copy(S.DEFAULT)
eq(chapter.heading.page_start,nil,'historic profile has no override')
eq(S.validate(chapter),true,'historic v1 chapter setting absent is valid')
local fb_old=assert(S.css(chapter,'fb2'))
eq(fb_old:find('page-break-before:',1,true),nil,
  'historic FB2 leaves publisher and KOReader page breaks unchanged')
local forced=assert(S.set(chapter,'heading','page_start','always'))
eq(forced.heading.page_start,'always','new chapter page saved as typed setting')
eq(chapter.heading.page_start,nil,'setter does not mutate caller')
local fb_forced=assert(S.css(forced,'fb2'))
eq(fb_forced:find('section > title {',1,true)~=nil,true,
 'main FB2 section title targeted')
eq(fb_forced:find('page-break-before: always !important;',1,true)~=nil,true,
 'CREngine supported forced new page CSS')
eq(fb_forced:find('section > epigraph {',1,true)~=nil,true,
 'epigraph style unaffected by chapter control')
local eb_forced=assert(S.css(forced,'epub'))
eq(eb_forced:find('h1 { font-size: 140%;',1,true)~=nil,true,
 'EPUB h1 rules are emitted')
eq(eb_forced:find('h2 { font-size: 140%;',1,true)~=nil,true,
 'EPUB h2 chapter rules are emitted')
eq(eb_forced:find('page-break-before: always !important;',1,true)~=nil,true,
 'EPUB chapter page start supported')
local noforce=assert(S.set(forced,'heading','page_start','auto'))
eq(noforce.heading.page_start,'auto','disable forced new page')
eq(S.css(noforce,'fb2'):find('page-break-before: auto !important;',1,true)~=nil,
 true,'native FB2 always can be overridden when explicitly requested')
local inherited=assert(S.set(noforce,'heading','page_start','inherit'))
eq(inherited.heading.page_start,nil,'return to inherited behavior')
eq(S.css(inherited,'fb2'),fb_old,'inherit restores byte-identical legacy CSS')
eq(S.set(chapter,'heading','page_start','before-every-paragraph'),nil,
 'reject unsupported page-break setting')
local injected=S.copy(chapter)
injected.heading.page_start='always; body { display:none }'
eq(S.validate(injected),false,'reject CSS injection via page-start property')
eq(S.css(injected,'epub'),nil,'malicious chapter policy never reaches CSS')
local historical=S.copy(S.DEFAULT)
eq(S.validate(historical),true,'old profile without mode valid')
local a=assert(S.css(S.DEFAULT,'fb2'))
eq(a,assert(S.css(S.copy(S.DEFAULT),'fb2')),'deterministic CSS')
print('CROSSREADER_GUI_STYLE_PROFILES_PASS checks='..checks..' cssSafe=true fb2Epub=true noPageParity=true')
