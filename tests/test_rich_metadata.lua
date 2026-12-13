package.path="./?.lua;"..package.path
local M=require("libraryxmetadata")
local Model=require("model")
local C=require("libraryxcatalog")
local F=require("libraryxfilters")
local fb=[=[<?xml version="1.0" encoding="UTF-8"?>
<f:FictionBook xmlns:f="urn:fb2"><f:description><f:title-info>
<f:genre>sf</f:genre><f:genre>history</f:genre>
<f:author><f:first-name>Иван</f:first-name><f:middle-name>Петрович</f:middle-name><f:last-name>Серов</f:last-name><f:nickname>Перо</f:nickname></f:author>
<f:author><f:nickname>Solo</f:nickname></f:author><f:book-title>A &amp; B &#x41;</f:book-title>
<f:annotation><f:p>one <f:emphasis>two</f:emphasis> three</f:p><f:p><![CDATA[four < five]]></f:p></f:annotation>
<f:date value="2009-01-02">2009</f:date><f:lang>ru</f:lang>
<f:sequence name="Saga" number="2"><f:sequence name="Arc" number="7.5"/></f:sequence>
<f:sequence name="Second &gt; Third" number="12"/>
</f:title-info><f:publish-info><f:publisher>Press</f:publisher><f:year>2021</f:year><f:isbn>978-1</f:isbn><f:sequence name="Print" number="1"/></f:publish-info>
<f:document-info><f:id>id1</f:id><f:version>2.1</f:version></f:document-info></f:description><body>unparsed]=]
local r=assert(M.fb2(fb))
assert(r.title=="A & B A" and r.authors[1].name=="Серов Иван Петрович" and r.authors[2].name=="Solo")
assert(r.description=="one two three\nfour < five",r.description)
assert(r.date=="2009-01-02" and r.date_text=="2009" and r.publication_year=="2021" and r.publisher=="Press" and r.isbn=="978-1" and r.identifier=="id1" and r.version=="2.1")
assert(#r.series==4 and r.series[2].path=="Saga / Arc" and r.series[2].number==7.5 and r.series[2].parent=="Saga")
assert(r.series[3].path=="Second > Third")
local b=Model.bookRecord("/a.fb2",{}, {title="native",authors="native",series="old"}, {}, 1)
M.merge(b,r,{nickname=true})
assert(b.authors[1]=="Серов Иван Петрович Перо" and b.authors[2]=="Solo" and b.series=="Saga")
assert(#M.series(b)==4 and M.seriesText(b):find("Saga / Arc #7.5",1,true))
local groups=C.authorBooks({b});assert(groups["Saga / Arc"][1].series_index==7.5)
assert(F.summary({b}).series["Saga / Arc"]==1)
local custom=Model.bookRecord("/a.fb2",{}, {title="Mine",authors="Me",series="My series",series_index=99,keywords="mine"}, {}, 1)
M.merge(custom,assert(M.fb2(fb)),{custom={title="Mine",authors="Me",series="My series",keywords="mine"}})
assert(custom.title=="Mine" and custom.authors[1]=="Me" and custom.genres[1]=="mine" and #M.series(custom)==1 and #custom.series_list==5)
local epub=assert(M.epub([[<package xmlns="urn:opf" unique-identifier="u"><metadata xmlns:dc="urn:dc">
<dc:title>EPUB title</dc:title><dc:identifier id="bad">other</dc:identifier><dc:identifier id="u">urn:isbn:978123</dc:identifier>
<dc:creator id="a">Alice</dc:creator><dc:creator id="e">Editor</dc:creator><meta refines="#e" property="role">edt</meta><meta refines="#a" property="file-as">Alice, A</meta>
<dc:date>2019-01-01</dc:date><dc:language>en</dc:language><dc:publisher>Pub</dc:publisher><dc:subject>SF</dc:subject>
<meta id="s" property="belongs-to-collection">Series One</meta><meta refines="#s" property="collection-type">series</meta><meta refines="#s" property="group-position">3.5</meta>
<meta id="t" property="belongs-to-collection">Series Two</meta><meta refines="#t" property="collection-type">series</meta>
<meta id="c" property="belongs-to-collection">Not a series</meta><meta refines="#c" property="collection-type">set</meta>
<meta name="calibre:series" content="Calibre"/><meta name="calibre:series_index" content="9"/>
</metadata></package>]]))
assert(epub.identifier=="urn:isbn:978123" and epub.isbn=="978123" and epub.publication_year=="2019" and #epub.authors==1 and epub.authors[1].file_as=="Alice, A")
assert(#epub.series==3 and epub.series[1].number==3.5 and epub.series[3].number==9)
local cp=[[<?xml version="1.0" encoding="windows-1251"?><FictionBook><description><title-info><book-title>]]..string.char(207,240,232,226,229,242)..[[</book-title></title-info></description>]]
assert(M.fb2(cp).title=="Привет")
local function u16encode(ascii,be)
    local out={}
    for i=1,#ascii do local c=ascii:byte(i);out[#out+1]=be and string.char(0,c) or string.char(c,0) end
    return table.concat(out)
end
for _,be in ipairs{false,true} do
    local out={be and "\254\255" or "\255\254",u16encode([[<?xml version="1.0" encoding="UTF-16"?><FictionBook><description><title-info><book-title>]],be)}
    for _,c in ipairs{0x41f,0x440,0x438,0x432,0x435,0x442} do
        out[#out+1]=be and string.char(math.floor(c/256),c%256) or string.char(c%256,math.floor(c/256))
    end
    out[#out+1]=u16encode("</book-title></title-info></description>",be)
    assert(M.fb2(table.concat(out)).title=="Привет")
end
assert(not M.fb2("<!DOCTYPE x [<!ENTITY z SYSTEM 'file:///etc/passwd'>]><FictionBook><description/>"))
assert(not M.fb2("<FictionBook><description><title-info></description>"))
assert(not M.fb2(string.rep("x",M.MAX_XML+1)))
print("test_rich_metadata: PASS")
