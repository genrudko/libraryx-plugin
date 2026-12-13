"""Reproduce the observed missing-genre ratio using synthetic FB2 ZIPs."""
import sys,zipfile,re
from pathlib import Path
src,dst=map(Path,sys.argv[1:3])
files=sorted(src.rglob("*.fb2.zip"))
assert len(files)==3000
assert src.resolve()!=dst.resolve()
for i,p in enumerate(files):
    out=dst/p.relative_to(src)
    out.parent.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(p) as z:
        names=z.namelist()
        assert len(names)==1
        data=z.read(names[0])
    # 53 of every 81 have no genre, one of these has no annotation.
    j=i%81
    if j<53:
        data,n=re.subn(rb"<genre>[^<]*</genre>",b"",data,count=1)
        assert n==1
    if j==0:
        data,n=re.subn(rb"<annotation>.*?</annotation>",b"",data,count=1,flags=re.S)
        assert n==1
    if j==1:
        data=data.replace(b"<date>2020</date>",b'<date value="2020-03-01">2020</date>',1)
    if j==2:
        data=data.replace(b"<date>2020</date>",b'<date value="2020-03-01"/>',1)
    if j==3:
        data=data.replace(b"<date>2020</date>",b'<date>Spring 2020</date>',1)
    if j==4:
        data,n=re.subn(rb"<sequence[^>]*/>",b"",data,count=1)
        assert n==1
    with zipfile.ZipFile(out,"w",zipfile.ZIP_DEFLATED,compresslevel=3) as z:
        z.writestr(names[0],data)
print("Created",len(files),"mixed archives")

# Separate focused specimens for genre_qa_probe.lua.
d=dst.parent/"genre-lab"
d.mkdir(exist_ok=True)
cases={
 'no_genre':'',
 'blank_genre':'<genre> </genre>',
 'keyword':'<keywords>магия, приключения; история</keywords>',
 'keyword_date':'<keywords>магия, приключения; история</keywords><date value="2009-01-02">2009</date>',
 'date_attr':'<date value="2009-01-02"/>',
 'date_text':'<date>21 мая 2011</date>',
 'date_both':'<date value="2018-03-01">Весна 2018</date>',
 'source_genre':'</title-info><src-title-info><genre>sf</genre><book-title>Source</book-title></src-title-info><title-info>',
 'unknown_genre':'<genre>sf_unknown</genre><keywords>my words</keywords>',
 'no_genre_no_series':'',
}
for name,extra in cases.items():
    series='' if name=='no_genre_no_series' else '<sequence name="Серия" number="2"/>'
    xml=f'''<?xml version="1.0" encoding="UTF-8"?><FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0"><description><title-info><author><first-name>Иван</first-name><last-name>Петров</last-name></author><book-title>{name}</book-title><annotation><p>Описание.</p></annotation><lang>ru</lang>{series}{extra}</title-info><document-info><id>{name}</id><version>1.0</version></document-info></description><body><section><p>Тестовая страница.</p></section></body></FictionBook>'''
    with zipfile.ZipFile(d/(name+".fb2.zip"),"w",zipfile.ZIP_DEFLATED) as z:
        z.writestr(name+".fb2",xml)
